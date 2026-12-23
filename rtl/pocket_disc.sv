// Single-track, 2048-byte/sector disc host. APF slot 0 is a deferred ISO.
// Hold the request payload stable from launch until the bridge replies.
// The sector RAM has one clock per port. Only its ownership crosses clocks.
module pocket_disc (
    input wire clk, reset_n, bridge_clk,
    input wire [31:0] disc_bytes, bridge_addr, bridge_wr_data,
    input wire bridge_wr,
    output reg target_dataslot_read = 0,
    input wire target_dataslot_ack, target_dataslot_done,
    input wire [2:0] target_dataslot_err,
    output wire [15:0] target_dataslot_id,
    output wire [31:0] target_dataslot_slotoffset,
    output wire [31:0] target_dataslot_bridgeaddr,
    output wire [31:0] target_dataslot_length,
    input wire [31:0] disc_req,
    input wire disc_req_en, disc_reset_n,
    output reg disc_error, disc_present,
    output reg [15:0] cd_data,
    output reg cd_wr, cd_data_en, cd_info_en
);
    assign target_dataslot_id = 16'd0;
    assign target_dataslot_bridgeaddr = 32'h30000000;
    assign target_dataslot_length = 32'd2048;

    // The slot size is static throughout a session. Mount only a complete
    // image with lead-out representable through 99 minutes 59 seconds 74 frames.
    wire valid_size = disc_bytes[10:0] == 0 && disc_bytes != 0 &&
                      disc_bytes <= 32'd921290752;
    reg [18:0] slot_size = 0;
    always @(posedge bridge_clk) slot_size <= valid_size ? disc_bytes[29:11] : 19'd0;
    reg [18:0] size_meta, size_sync, size_prev;
    always @(posedge clk) begin
        size_meta <= slot_size;
        size_sync <= size_meta;
        size_prev <= size_sync;
    end

    reg [18:0] request_lba, host_lba;
    reg request;
    reg [2:0] req_sync = 0;
    reg reply = 0, reply_failed = 0;
    reg [2:0] reply_sync, busy_sync;
    reg [1:0] fail_sync;
    reg [1:0] host = 0;
    localparam H_FREE=2'd0, H_START=2'd1, H_WAIT=2'd2, H_RETURN=2'd3;
    assign target_dataslot_slotoffset = {2'b0,host_lba,11'b0};
    reg [9:0] received;
    reg bad_transfer;
    wire write_sector = bridge_wr && bridge_addr[31:11] == 21'h060000 &&
                        (host == H_START || host == H_WAIT);
    reg [31:0] sector [0:511];
    reg [31:0] fetched;
    reg [9:0] index;
    always @(posedge bridge_clk)
        if (write_sector) sector[bridge_addr[10:2]] <= bridge_wr_data;
    always @(posedge clk) fetched <= sector[index[9:1]];

    always @(posedge bridge_clk) begin
        req_sync <= {req_sync[1:0],request};
        target_dataslot_read <= 0;
        if (write_sector) begin
            if (received[9] || bridge_addr[10:0] != {received[8:0],2'b0}) bad_transfer <= 1;
            received <= received + 1'b1;
        end
        case (host)
            H_FREE: if (req_sync[2]) begin
                host_lba <= request_lba;
                received <= 0;
                bad_transfer <= 0;
                target_dataslot_read <= 1;
                host <= H_START;
            end
            // APF keeps DONE high from the previous operation until it
            // dispatches this one. Never accept that old level as completion.
            H_START: if (!target_dataslot_done || target_dataslot_ack) host <= H_WAIT;
            H_WAIT: if (target_dataslot_done) begin
                reply_failed <= (target_dataslot_err != 0) || bad_transfer ||
                    (write_sector ? (received != 511 || bridge_addr[10:0] != 2044) :
                                    (received != 512));
                reply <= 1;
                host <= H_RETURN;
            end
            H_RETURN: if (!req_sync[2]) begin
                reply <= 0;
                host <= H_FREE;
            end
        endcase
    end
    always @(posedge clk) begin
        reply_sync <= {reply_sync[1:0],reply};
        fail_sync <= {fail_sync[0],reply_failed};
        busy_sync <= {busy_sync[1:0],host != H_FREE};
    end

    // The original CD controller indexes disc info and TOC records starting
    // at byte one. Its mixed-width RAM returns the low byte first.
    reg [7:0] mins, secs;
    reg [18:0] remain, mounted;
    reg [15:0] info;
    always @* begin
        case (index)
            10'd1: info = 16'h0101;
            10'd2: info = {secs,mins};
            10'd3: info = {8'd0,remain[7:0]};
            10'd9: info = 16'h0104;
            10'd11: info = 16'h0002;
            // Lead-out record following track one.
            10'd17: info = 16'h0204;
            10'd18: info = {mins,8'h00};
            10'd19: info = {remain[7:0],secs};
            default: info = 0;
        endcase
    end
    localparam MOUNT=4'd0, CALC=4'd1, TOC=4'd2, IDLE=4'd3,
               MINUTE=4'd4, SECOND=4'd5, OFFSET=4'd6, ISSUE=4'd7,
               WAIT_HOST=4'd8, PRIME=4'd9, SEND=4'd10;
    reg [3:0] state;
    reg [31:0] command;
    reg pending;
    reg [12:0] total_secs;
    reg [18:0] abs_frame;
    reg [18:0] next_lba;
    reg invalid;
    reg odd;
    // Both resets cancel a running read. A target request already launched
    // is drained by the bridge independently before a new owner may start.
    always @(posedge clk) begin
        cd_wr <= 0;
        disc_error <= 0;
        odd <= index[0];
        if (!reset_n) begin
            state <= MOUNT;
            mounted <= 0;
            request <= 0;
            pending <= 0;
            disc_present <= 0;
            cd_info_en <= 0;
            cd_data_en <= 0;
            index <= 0;
            next_lba <= 19'h7ffff;
        end else if (mounted!=0 && size_sync==0 && size_prev==0) begin
            // Tray opened during a command. The bridge still drains an
            // outstanding transfer, but its data may never reach the CPU.
            state <= MOUNT;
            mounted <= 0;
            request <= 0;
            pending <= 0;
            disc_error <= disc_reset_n && (state>=MINUTE || pending || disc_req_en);
            disc_present <= 0;
            cd_info_en <= 0;
            cd_data_en <= 0;
            index <= 0;
            next_lba <= 19'h7ffff;
        end else begin
            if (disc_req_en && (disc_req[31:24]==8'h10 || disc_req[31:24]==8'h20)) begin
                command <= disc_req;
                pending <= 1;
            end
            if (!disc_reset_n) pending <= 0;
            if (!disc_reset_n && state >= IDLE) begin
                state <= IDLE;
                request <= 0;
                cd_data_en <= 0;
                cd_info_en <= 0;
                next_lba <= 19'h7ffff;
            end else case (state)
                MOUNT: if (size_sync == size_prev) begin
                    mounted <= size_sync;
                    remain <= size_sync + 19'd150;
                    mins <= 0;
                    secs <= 0;
                    index <= 0;
                    if (size_sync != 0) state <= CALC;
                    else if (pending) begin
                        pending <= 0;
                        disc_error <= 1;
                    end
                end
                CALC: if (remain >= 4500) begin
                    remain <= remain - 19'd4500;
                    mins <= mins + 1'b1;
                end else if (remain >= 75) begin
                    remain <= remain - 19'd75;
                    secs <= secs + 1'b1;
                end else begin
                    cd_info_en <= 1;
                    state <= TOC;
                end
                TOC: begin
                    cd_data <= info;
                    cd_wr <= 1;
                    index <= index + 1'b1;
                    if (&index) begin
                        state <= IDLE;
                        disc_present <= 1;
                    end
                end
                IDLE: begin
                    cd_info_en <= 0;
                    cd_data_en <= 0;
                    disc_present <= 1;
                    if (size_sync != mounted && size_sync == size_prev) begin
                        disc_present <= 0;
                        next_lba <= 19'h7ffff;
                        state <= MOUNT;
                    end else if (pending && !busy_sync[2] && !reply_sync[2]) begin
                        pending <= 0;
                        state <= MINUTE;
                    end
                end
                MINUTE: begin
                    total_secs <= command[23:16] * 13'd60 + {5'd0,command[15:8]};
                    invalid <= command[23:16] > 99 || command[15:8] > 59 || command[7:0] > 74;
                    state <= SECOND;
                end
                SECOND: begin
                    abs_frame <= total_secs * 19'd75 + {11'd0,command[7:0]};
                    state <= OFFSET;
                end
                OFFSET: begin
                    request_lba <= command[31:24] == 8'h20 ? next_lba : abs_frame - 19'd150;
                    state <= ISSUE;
                end
                ISSUE: if (invalid || request_lba >= mounted) begin
                    disc_error <= 1;
                    state <= IDLE;
                end else begin
                    request <= 1;
                    next_lba <= request_lba + 1'b1;
                    state <= WAIT_HOST;
                end
                WAIT_HOST: if (reply_sync[2]) begin
                    request <= 0;
                    if (fail_sync[1]) begin
                        disc_error <= 1;
                        state <= IDLE;
                    end else begin
                        index <= 0;
                        cd_data_en <= 1;
                        state <= PRIME;
                    end
                end
                PRIME: begin
                    index <= 1;
                    state <= SEND;
                end
                SEND: begin
                    // Big-endian APF puts the first byte on D31..24.
                    cd_data <= odd ? {fetched[7:0],fetched[15:8]} :
                                     {fetched[23:16],fetched[31:24]};
                    cd_wr <= 1;
                    index <= index + 1'b1;
                    if (index == 0) state <= IDLE;
                end
                default: state <= MOUNT;
            endcase
        end
    end
endmodule
