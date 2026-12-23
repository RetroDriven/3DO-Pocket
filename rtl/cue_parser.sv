// Streaming parser for a single data track in one quoted BINARY file.
// Name bytes are tentative. Only open the path on done && ok, and check
// the combined directory/name/NUL length at the destination. start_lba is
// INDEX 01 in file frames, without the 150-frame disc lead-in.
module cue_parser (
    input  wire clk, clear, valid, eof,
    input  wire [7:0] ch,
    output reg name_wr,
    output reg [7:0] name_byte,
    output reg done, ok, raw,
    output reg [18:0] start_lba
);
    localparam [1:0] FILE_REC=0, TRACK_REC=1, INDEX_REC=2, COMPLETE=3;
    localparam [4:0] HEAD=0, KEY=1, COMMENT=2, QUOTE=3, NAME=4,
        SEP_NAME=5, NUMBER=6, NUM_END=7, SEP_NUM=8, VALUE=9,
        FIELD=10, TIMEVAL=11, TRAIL=12, CATALOG=13, ERROR=14,
        FINISHED=15, BOM2=16, BOM3=17;
    reg [4:0] state;
    reg [1:0] phase;
    reg [8:0] line_len;
    reg [7:0] name_len;
    reg [3:0] pos;
    reg [79:0] token;
    reg first_byte, catalog_seen, zero_seen, index_zero;
    wire newline = ch == 8'h0a || ch == 8'h0d;
    wire space_ch = ch == 8'h20 || ch == 8'h09;
    wire digit = ch >= "0" && ch <= "9";
    wire [7:0] upper = (ch >= "a" && ch <= "z") ? (ch & 8'hdf) : ch;
    wire bad_name = ch < 8'h20 || ch > 8'h7e || ch == "/" ||
        ch == 8'h5c || ch == ":" || ch == "*" || ch == "?" ||
        ch == "<" || ch == ">" || ch == "|" ||
        (name_len == 0 && (ch == "." || ch == " ")) ||
        (ch == "." && token[7:0] == ".");

    // Stagger the MSF conversion across input bytes. A file offset refers
    // to a physical frame in the BIN, including any stored pregap.
    reg [6:0] tens, minutes;
    reg [12:0] seconds;
    reg [15:0] scaled;
    wire [6:0] pair_value = tens + {3'b0,ch[3:0]};
    wire [6:0] ten_digit = {3'b0,ch[3:0]} * 7'd10;
    wire [18:0] frame_pos = {3'b0,scaled} * 19'd15 + {12'b0,pair_value};

    always @(posedge clk) begin
        name_wr <= 0;
        done <= 0;
        if (clear) begin
            state <= HEAD;
            phase <= FILE_REC;
            first_byte <= 1;
            catalog_seen <= 0;
            zero_seen <= 0;
            index_zero <= 0;
            line_len <= 0;
            name_len <= 0;
            name_byte <= 0;
            start_lba <= 0;
            raw <= 0;
            ok <= 0;
        end else if (eof && state != FINISHED) begin
            done <= 1;
            ok <= phase == COMPLETE && (state == HEAD || state == TRAIL ||
                  state == COMMENT || (state == KEY && token == "REM"));
            state <= FINISHED;
        end else if (valid && state != FINISHED) begin
            first_byte <= 0;
            line_len <= newline ? 9'd0 : line_len + 1'b1;
            if ((!newline && &line_len) || (ch < 32 && !newline && !space_ch))
                state <= ERROR;
            else case (state)
                HEAD: if (first_byte && ch == 8'hef) state <= BOM2;
                      else if (!space_ch && !newline) begin
                          token <= {72'd0,upper};
                          pos <= 1;
                          state <= KEY;
                      end
                BOM2: state <= ch == 8'hbb ? BOM3 : ERROR;
                BOM3: state <= ch == 8'hbf ? HEAD : ERROR;
                KEY: if (newline) state <= token == "REM" ? HEAD : ERROR;
                     else if (space_ch) begin
                         case (token)
                             "REM", "TITLE", "PERFORMER", "SONGWRITER", "ISRC":
                                 state <= COMMENT;
                             "CATALOG": begin
                                 state <= !catalog_seen && phase == FILE_REC ? CATALOG : ERROR;
                                 catalog_seen <= 1;
                                 pos <= 0;
                             end
                             "FILE": state <= phase == FILE_REC ? QUOTE : ERROR;
                             "TRACK": state <= phase == TRACK_REC ? NUMBER : ERROR;
                             "INDEX": state <= phase == INDEX_REC ? NUMBER : ERROR;
                             default: state <= ERROR;
                         endcase
                     end else if (pos == 10) state <= ERROR;
                     else begin
                         token <= {token[71:0],upper};
                         pos <= pos + 1'b1;
                     end
                CATALOG: if (digit) begin
                             pos <= pos + 1'b1;
                             if (pos == 12) state <= TRAIL;
                         end else if (!space_ch || pos != 0) state <= ERROR;
                COMMENT: if (newline) state <= HEAD;
                QUOTE: if (ch == 8'h22) begin
                           name_len <= 0;
                           token <= 0;
                           state <= NAME;
                       end else if (!space_ch) state <= ERROR;
                NAME: if (ch == 8'h22) begin
                          state <= name_len > 4 && token[31:0] == ".BIN" ? SEP_NAME : ERROR;
                      end else if (&name_len || bad_name) state <= ERROR;
                      else begin
                          name_len <= name_len + 1'b1;
                          name_byte <= ch;
                          name_wr <= 1;
                          token <= {token[71:0],upper};
                      end
                SEP_NAME: state <= space_ch ? VALUE : ERROR;
                NUMBER: if (ch == "0") state <= NUM_END;
                        else if (!space_ch) state <= ERROR;
                NUM_END: begin
                    index_zero <= ch == "0";
                    if (ch == "1") state <= SEP_NUM;
                    else if (ch == "0" && phase == INDEX_REC && !zero_seen) begin
                        zero_seen <= 1;
                        state <= SEP_NUM;
                    end else state <= ERROR;
                end
                SEP_NUM: state <= space_ch ? VALUE : ERROR;
                VALUE: if (newline) state <= ERROR;
                       else if (!space_ch) begin
                           pos <= 1;
                           if (phase == INDEX_REC) begin
                               tens <= ten_digit;
                               state <= digit ? TIMEVAL : ERROR;
                           end else begin
                               token <= {72'd0,upper};
                               state <= FIELD;
                           end
                       end
                FIELD: if (space_ch || newline) begin
                           state <= newline ? HEAD : TRAIL;
                           if (phase == FILE_REC && token == "BINARY") phase <= TRACK_REC;
                           else if (phase == TRACK_REC && (token == "MODE1/2352" ||
                                                           token == "MODE1/2048")) begin
                               raw <= token == "MODE1/2352";
                               phase <= INDEX_REC;
                           end else state <= ERROR;
                       end else if (pos == 10) state <= ERROR;
                       else begin
                           token <= {token[71:0],upper};
                           pos <= pos + 1'b1;
                       end
                TIMEVAL: begin
                    pos <= pos + 1'b1;
                    if ((pos == 2 || pos == 5) ? ch != ":" : !digit) state <= ERROR;
                    else case (pos)
                        1: minutes <= pair_value;
                        2: seconds <= {6'b0,minutes} * 13'd60;
                        3: tens <= ten_digit;
                        4: if (pair_value > 59) state <= ERROR;
                           else seconds <= seconds + {6'b0,pair_value};
                        5: scaled <= {3'b0,seconds} * 16'd5;
                        6: tens <= ten_digit;
                        7: if (pair_value > 74 || (index_zero && frame_pos != 0))
                               state <= ERROR;
                           else begin
                               state <= TRAIL;
                               if (!index_zero) begin
                                   start_lba <= frame_pos;
                                   phase <= COMPLETE;
                               end
                           end
                        default: state <= ERROR;
                    endcase
                end
                TRAIL: if (newline) state <= HEAD;
                       else if (!space_ch) state <= ERROR;
                default: state <= ERROR;
            endcase
        end
    end
endmodule
