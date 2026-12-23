// Slot 0 always retains the picker selection. Only slot 3 can be opened. All command and file state is in the bridge domain.
// Reinitialize on each new selection. Read-only file and path requests only.
// A missing or malformed image falls back to BIOS with no media.
module media_mount #(parameter integer RETRY_BITS=0) (
    input wire bridge_clk, enable, allow_reopen,
    input wire [31:0] disc_bytes, datatable_q, bridge_addr, bridge_wr_data,
    input wire bridge_rd, bridge_wr,
    output wire [31:0] path_q,
    output reg stream_slot=0,
    output reg [3:0] mount_step=0,
    output reg [3:0] mount_error=0,
    output reg [31:0] cooked_bytes=0,
    output reg mounted=0,
    input wire sector_read,
    input wire [31:0] sector_offset,
    output reg target_dataslot_read=0, target_dataslot_getfile=0, target_dataslot_openfile=0,
    output reg [31:0] target_dataslot_slotoffset=0, target_dataslot_bridgeaddr=0, target_dataslot_length=0,
    input wire target_dataslot_ack, target_dataslot_done,
    input wire [2:0] target_dataslot_err
);
    localparam [5:0] NEW_FILE=0, GET_PATH=1, START_CMD=2, WAIT_CMD=3,
        FIND_WAIT=4, FIND=5, PREFIX_WAIT=6, PREFIX=7, READ_CUE=8,
        CUE_WAIT=9, CUE_BYTE=10, CUE_EOF=11, CUE_END=12, PAD=13,
        OPEN_BIN=14, TABLE=15, HEADER=16, CHECK=17, DIV_INIT=18, DIV=19,
        VALIDATE=20, FAIL=21, LIVE=22, ADDRESS=23, READ_SECTOR=24, EMPTY=25, RETRY=26;
    // Only retry a completed probe. Never repeat an outstanding command,
    // a game sector or a failed CUE parse. Keep one budget per probe.
    reg [1:0] retries;
    reg [(RETRY_BITS>0 ? RETRY_BITS : 1)-1:0] retry_delay;
    reg [5:0] retry_state;
    reg [5:0] state=NEW_FILE, resume_state;
    reg [27:0] timer;
    reg from_cue, raw_track;
    reg [18:0] first, absolute_sector;
    reg [31:0] file_size;
    reg [12:0] cursor;
    reg [8:0] prefix_len;
    reg [10:0] received;
    reg bad_data;
    reg [31:0] scratch[0:1023];
    reg [31:0] scratch_q;
    wire receiving=(state==START_CMD || state==WAIT_CMD);
    wire upload=receiving && bridge_wr &&
        ((bridge_addr[31:12]==20'h32000 && (resume_state==CUE_WAIT || resume_state==CHECK)) ||
         (bridge_addr[31:8]==24'h310000 && resume_state==FIND_WAIT));
    // Only one transaction is outstanding. Treat short, missing and
    // out-of-order bridge words as failed commands, even with host status OK.
    always @(posedge bridge_clk) begin
        if(upload) scratch[bridge_addr[11:2]]<=bridge_wr_data;
        scratch_q<=scratch[cursor[11:2]];
    end
    wire [7:0] ch=cursor[1:0]==0 ? scratch_q[31:24] :
                  cursor[1:0]==1 ? scratch_q[23:16] :
                  cursor[1:0]==2 ? scratch_q[15:8] : scratch_q[7:0];

    // Build the OPEN parameter block in the same directory as the selected
    // CUE. A separate output RAM prevents a partial-word filename overwrite.
    wire name_wr, parse_done, parse_ok, cue_raw;
    wire [7:0] name_byte;
    wire [18:0] cue_first;
    cue_parser parse(.clk(bridge_clk), .clear(state==NEW_FILE || state==READ_CUE),
        .valid(state==CUE_BYTE), .eof(state==CUE_EOF), .ch(ch),
        .name_wr(name_wr), .name_byte(name_byte), .done(parse_done),
        .ok(parse_ok), .raw(cue_raw), .start_lba(cue_first));
    reg [8:0] path_len;
    reg [23:0] pack_bytes;
    reg [31:0] path_mem[0:63];
    reg [31:0] path_word;
    reg path_valid;
    assign path_q=path_valid ? path_word : 32'd0;
    wire append_byte=(state==PREFIX || name_wr || state==PAD) && !path_len[8];
    wire [7:0] next_byte=state==PREFIX ? ch : (name_wr ? name_byte : 8'h00);
    always @(posedge bridge_clk) begin
        if(state==NEW_FILE) path_len<=0;
        else if(append_byte) begin
            pack_bytes<={pack_bytes[15:0],next_byte};
            if(path_len[1:0]==3)path_mem[path_len[7:2]]<={pack_bytes,next_byte};
            path_len<=path_len+1'b1;
        end
        if(bridge_rd)begin
            // Flags at 0x100 and size at 0x104 must always read zero.
            path_valid<=bridge_addr[23:8]==0;
            path_word<=path_mem[bridge_addr[7:2]];
        end
    end

    reg cooked0,cooked1,sync0,sync1,sync2,mode1,label0,label1;
    // Size may be divisible by both 2048 and 2352. Identify the 3DO volume
    // label and the physical sync/mode bytes before choosing a sector stride.
    always @(posedge bridge_clk) if(upload && resume_state==CHECK) begin
        case(bridge_addr[4:2])
            0:begin
                cooked0<=bridge_wr_data==32'h015a5a5a;
                sync0<=bridge_wr_data==32'h00ffffff;
            end
            1:begin
                cooked1<=bridge_wr_data[31:8]==24'h5a5a01;
                sync1<=bridge_wr_data==32'hffffffff;
            end
            2:sync2<=bridge_wr_data==32'hffffff00;
            3:mode1<=bridge_wr_data[7:0]==1;
            4:label0<=bridge_wr_data==32'h015a5a5a;
            5:label1<=bridge_wr_data[31:8]==24'h5a5a01;
            default:;
        endcase
    end
    wire raw_label=sync0 && sync1 && sync2 && mode1 && label0 && label1;
    wire iso_label=cooked0 && cooked1;
    reg [30:0] remainder,divisor;
    reg [18:0] blocks;
    reg [4:0] divide_count;
    wire [31:0] difference={1'b0,remainder}-{1'b0,divisor};
    wire [18:0] logical_blocks=blocks-first;
    wire [31:0] raw_position=absolute_sector*32'd2352;
    wire [31:0] cooked_position={2'b00,absolute_sector,11'd0};
    reg [31:0] sector_position;
    // Slot 3 is optional, deferred, read-only and independent of both
    // the selected name (0) and the nonvolatile file (2). Its size is
    // table word 7. Capture only a fresh write belonging to this OPEN.
    reg reopening, refreshed, size_written;
    reg [31:0] selected_size, opened_size;
    wire [31:0] candidate_size = refreshed ? selected_size : disc_bytes;
    localparam integer TABLE_BITS = RETRY_BITS>11 ? RETRY_BITS : 11;
    reg [TABLE_BITS-1:0] table_wait;
    wire slot_write = bridge_wr && bridge_addr==32'hf800201c;
    always @(posedge bridge_clk) begin
        if(!enable || state==OPEN_BIN)size_written<=0;
        else if(slot_write)begin opened_size<=bridge_wr_data;size_written<=1;end
    end
    // A successful host return does not guarantee usable data.
    // Ignore a stale header unless all eight words arrived in order.
    reg saw_ack,empty_path;
    always @(posedge bridge_clk)begin
        if(!receiving)begin saw_ack<=0;empty_path<=0;end
        else begin
            if(target_dataslot_ack)saw_ack<=1;
            if(upload && resume_state==FIND_WAIT && bridge_addr[7:0]==0)
                empty_path<=bridge_wr_data[31:24]==0;
        end
    end
    wire invalid_header=(!iso_label && !raw_label) || (from_cue && raw_track!=raw_label);
    wire short_probe=(resume_state==CHECK && received!=8) ||
                     (resume_state==CUE_WAIT && {received,2'd0}<file_size[12:0]);
    wire bad_reply=bad_data || (received==0 && resume_state!=TABLE) ||
                   short_probe || (resume_state==CHECK && invalid_header) ||
                   (resume_state==FIND_WAIT && empty_path);
    // Hold the slot ID until the command engine has sampled its queue.
    // Preserve the last attempted step when an operation fails.
    always @(posedge bridge_clk) begin
        if(!enable)begin stream_slot<=0;mount_step<=0;mount_error<=0;end
        else begin
            case(state)
                NEW_FILE: mount_step<=1;
                GET_PATH: begin stream_slot<=0;mount_step<=2;end
                OPEN_BIN: begin stream_slot<=1;mount_step<=reopening ? 3 : 6;end
                TABLE: mount_step<=reopening ? 4 : 7;
                READ_CUE: begin stream_slot<=refreshed;mount_step<=5;end
                HEADER: mount_step<=8;
                DIV_INIT: mount_step<=9;
                LIVE: mount_step<=10;
                default:;
            endcase
            // CD digit 2: host result 0..7, local failure 8..F.
            if(state==WAIT_CMD && target_dataslot_done)begin
                if(target_dataslot_err!=0)mount_error<={1'b0,target_dataslot_err};
                else if(bad_data)mount_error<=4'hb;
                else if(received==0 && resume_state!=TABLE)mount_error<=4'ha;
                else if(short_probe)mount_error<=4'hc;
                else if(resume_state==CHECK && invalid_header)mount_error<=4'hd;
                else if(resume_state==FIND_WAIT && empty_path)mount_error<=4'he;
                else mount_error<=0;
            end else if(receiving && &timer)mount_error<=saw_ack ? 4'h9 : 4'h8;
            else if(state==FIND && (cursor[12:8]!=0 || {received,2'b00}<=cursor ||
                     (ch==0 && (prefix_len==0 || cursor<={4'b0,prefix_len})))) mount_error<=4'hf;
        end
    end
    always @(posedge bridge_clk) begin
        target_dataslot_read<=0;
        target_dataslot_getfile<=0;
        target_dataslot_openfile<=0;
        if(!receiving) begin
            timer<=0;
            if(state==GET_PATH || state==READ_CUE || state==OPEN_BIN || state==HEADER)begin
                received<=0;bad_data<=0;
            end
        end else begin
            timer<=timer+1'b1;
            if(upload)begin
                if(received[10] || bridge_addr[11:0]!={received[9:0],2'b0}) bad_data<=1;
                received<=received+1'b1;
            end
        end
        if(!enable) begin
            state<=NEW_FILE; mounted<=0; cooked_bytes<=0; retries<=0;
            reopening<=0;refreshed<=0;
        end else case(state)
            NEW_FILE:begin
                cursor<=0; first<=0; absolute_sector<=0;
                prefix_len<=0; raw_track<=0; from_cue<=0;
                file_size<=candidate_size;
                // A warm switch always binds the selected filename into
                // a new stream, even with a plausible old length. Never
                // read a switched image through the outgoing file handle.
                if(allow_reopen && !refreshed)begin
                    reopening<=1;state<=GET_PATH;
                end
                else if(candidate_size==0 || candidate_size>32'd1058044848)state<=FAIL;
                else if(candidate_size<=4096)begin from_cue<=1;state<=GET_PATH;end
                else state<=HEADER;
            end
            GET_PATH:begin
                target_dataslot_getfile<=1;resume_state<=FIND_WAIT;state<=START_CMD;
            end
            START_CMD:begin
                // APF leaves DONE high until dispatching the new command.
                if(!target_dataslot_done || target_dataslot_ack)state<=WAIT_CMD;
                if(&timer)state<=FAIL; // never overlap an outstanding command
            end
            WAIT_CMD:begin
                if(target_dataslot_done)begin
                    if(RETRY_BITS>0 && retries!=3 &&
                       (target_dataslot_err!=0 || bad_reply))begin
                        retries<=retries+1'b1;
                        retry_delay<='1;
                        case(resume_state)
                            FIND_WAIT:retry_state<=GET_PATH;
                            CUE_WAIT:retry_state<=READ_CUE;
                            TABLE:retry_state<=OPEN_BIN;
                            default:retry_state<=HEADER;
                        endcase
                        state<=RETRY;
                    end else if(target_dataslot_err!=0 || bad_reply)state<=FAIL;
                    else begin state<=resume_state; retries<=0; end
                end else if(&timer)state<=FAIL; // never overlap an outstanding command
            end
            RETRY:if(retry_delay==0)state<=retry_state;
                  else retry_delay<=retry_delay-1'b1;
            FIND_WAIT:state<=FIND;
            FIND:begin
                if(cursor[12:8]!=0 || {received,2'b00}<=cursor)state<=FAIL;
                else if(ch==0)begin
                    if(prefix_len==0 || cursor<={4'b0,prefix_len})state<=FAIL;
                    else begin
                        // Preserve the entire selected name on the recovery
                        // pass. A normal CUE uses just the folder prefix.
                        if(reopening) prefix_len<=cursor[8:0];
                        cursor<=0;state<=PREFIX_WAIT;
                    end
                end else begin
                    if(ch==8'h2f)prefix_len<=cursor[8:0]+1'b1;
                    cursor<=cursor+1'b1;
                    state<=FIND_WAIT;
                end
            end
            PREFIX_WAIT:state<=PREFIX;
            PREFIX:begin
                if(cursor[8:0]+1'b1==prefix_len)begin cursor<=0;state<=reopening ? PAD : READ_CUE;end
                else begin cursor<=cursor+1'b1;state<=PREFIX_WAIT;end
            end
            READ_CUE:begin
                target_dataslot_bridgeaddr<=32'h32000000;target_dataslot_slotoffset<=0;
                target_dataslot_length<=file_size;
                target_dataslot_read<=1;
                state<=START_CMD;resume_state<=CUE_WAIT;
            end
            CUE_WAIT:begin
                if(cursor==0 && {received,2'd0} < file_size[12:0])state<=FAIL;
                else state<=CUE_BYTE;
            end
            CUE_BYTE:begin
                cursor<=cursor+1'b1;
                state<=(cursor+1'b1==file_size[12:0]) ? CUE_EOF : CUE_WAIT;
            end
            CUE_EOF:state<=CUE_END;
            CUE_END:if(parse_done)begin
                if(!parse_ok || path_len[8] || cue_first>449848)state<=FAIL;
                else begin
                    first<=cue_first;absolute_sector<=cue_first;
                    raw_track<=cue_raw;state<=PAD;
                end
            end
            PAD:if(path_len[8])state<=OPEN_BIN;
            OPEN_BIN:begin
                target_dataslot_openfile<=1;state<=START_CMD;
                resume_state<=TABLE;table_wait<=0;
            end
            TABLE:begin
                // APF >=2.3 writes slot 3 length (table word 7) on OPEN.
                // Wait for a fresh write on recovery. The previous BIN's
                // length can still be in the table, even with a valid stride.
                table_wait<=slot_write ? 0 : table_wait+1'b1;
                if(!slot_write && table_wait[4] && opened_size!=0 && opened_size<=32'd1058044848 &&
                   size_written && (reopening || opened_size>4096))begin
                    if(reopening)begin
                        selected_size<=opened_size;refreshed<=1;reopening<=0;
                        state<=NEW_FILE;
                    end else begin file_size<=opened_size;state<=HEADER;end
                end else if(!slot_write && &table_wait)state<=FAIL;
            end
            HEADER:begin
                target_dataslot_bridgeaddr<=32'h32000000;
                target_dataslot_slotoffset<=raw_track ? raw_position : cooked_position;
                target_dataslot_length<=32;
                target_dataslot_read<=1;
                state<=START_CMD;resume_state<=CHECK;
            end
            CHECK:begin
                if(received!=8 || (!iso_label && !raw_label) ||
                   (from_cue && raw_track!=raw_label))state<=FAIL;
                else begin raw_track<=raw_label;state<=DIV_INIT;end
            end
            DIV_INIT:begin
                // Divide by the physical stride once per mount in 19 clocks.
                divisor<=raw_track ? (31'd2352<<18) : (31'd2048<<18);
                remainder<=file_size[30:0];blocks<=0;divide_count<=19;state<=DIV;
            end
            DIV:begin
                if(!difference[31])remainder<=difference[30:0];
                divisor<=divisor>>1;
                blocks<={blocks[17:0],~difference[31]};
                divide_count<=divide_count-1'b1;
                if(divide_count==1)state<=VALIDATE;
            end
            VALIDATE:begin
                if(remainder!=0 || blocks<=first || logical_blocks>449849)state<=FAIL;
                else begin
                    cooked_bytes<={2'b0,logical_blocks,11'd0};
                    mounted<=1;state<=LIVE;
                end
            end
            FAIL:begin cooked_bytes<=0;mounted<=1;state<=EMPTY;end
            EMPTY:state<=EMPTY;
            LIVE:if(sector_read)begin
                absolute_sector<=first+sector_offset[29:11];state<=ADDRESS;
            end
            ADDRESS:begin
                sector_position<=raw_track ? raw_position : cooked_position;
                state<=READ_SECTOR;
            end
            READ_SECTOR:begin
                target_dataslot_bridgeaddr<=32'h30000000;
                target_dataslot_slotoffset<=sector_position+(raw_track ? 32'd16 : 32'd0);
                target_dataslot_length<=2048;
                target_dataslot_read<=1;state<=LIVE;
            end
            default:state<=FAIL;
        endcase
    end
endmodule

