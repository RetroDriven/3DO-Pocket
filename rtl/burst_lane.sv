// One of the two 16-bit AS1C8M16PL dies used as independent VRAM lanes.
// CLK_MEM = 100 MHz. Output CLK is a forwarded divide-by-two signal.
// This is a synchronous, fixed-latency controller. Only asynchronous mode
// is used during the CRE write. No burst crosses a 64-word boundary.
// Addresses in this module always refer to 16-bit words on ONE chip.
module pocket_vram_lane (
    input wire clk, reset_n,
    input wire ras, rd,
    input wire [1:0] wr,
    input wire [17:0] addr,
    input wire [15:0] wdata,
    // Independent one-word BIOS port. A18 separates it from all VRAM.
    input wire bios_req, bios_write,
    input wire [17:0] bios_addr,
    input wire [15:0] bios_data,
    output reg [15:0] bios_q,
    output reg bios_done,
    output reg [15:0] rdata,
    output wire wait_cpu,
    input wire block_rd, block_wr, block_fill,
    input wire [17:0] block_addr,
    input wire [31:0] block_data,
    output reg [31:0] block_q,
    output reg block_ack,
    output wire block_busy, block_store,
    output reg initialized,
    output reg [21:16] ram_a,
    inout wire [15:0] ram_dq,
    output reg ram_clk, ram_cre,
    output wire ram_ce1_n,
    output reg ram_adv_n, ram_ce0_n, ram_oe_n, ram_we_n,
    output reg ram_ub_n, ram_lb_n
);
    // BCR[15]=0 burst, [14]=1 fixed, [13:11]=4, [10,8]=0,
    // [5:4]=01, [3]=1 no wrap, [2:0]=111 continuous.
    localparam [15:0] BCR = 16'h601f;
    localparam [3:0] CONFIGURE=0, IDLE=1, ADDRESS=2, WAITING=3,
                     TRANSFER=4, RELEASE=5, RECOVER=6;
    reg [3:0] state;
    reg [4:0] tick;
    reg [5:0] column;
    // The pair ACK advances SREG_POS on the falling pin-clock
    // phase. Sample the asynchronous MLAB read on the next rising
    // phase, one memory clock before launching the next pair.
    // Address and first data are already held during WAITING.
    (* preserve *) reg [31:0] block_pipe;
    always @(posedge clk) block_pipe <= block_data;
    reg [15:0] dq_out, lower;
    // One input capture point per pin. Route a registered copy to the
    // scalar result or the two halves of the block result on the next
    // memory edge. The external samples are still 20 ns apart.
    (* useioff = 1 *) reg [15:0] dq_in;
    reg got_word, got_low;
    // The remote part sees our forwarded rising edge after the FPGA
    // output delay. Sample on the following half memory-clock edge,
    // about 5 ns later, before the next PSRAM word can appear.
    always @(negedge clk) dq_in<=ram_dq;
    reg drive, is_block, writing;
    reg is_bios;
    reg [15:0] single_data;
    reg old_ras,old_rd,old_wr,pending;
    reg [17:0] saved_addr;
    reg [15:0] saved_data;
    reg [1:0] saved_mask;
    wire block_request = block_rd || block_wr || block_fill;
    reg posted,tail_valid;
    reg [17:0] tail_addr;
    reg [15:0] tail_data, second_word;
    reg [1:0] tail_mask;
    reg two_words;
    // Older page transfers drain before a scalar. A posted word,
    // in turn, must reach the pins before any later row transfer.
    wire take_block = block_request && !(pending && posted);
    wire pack_pair = posted && tail_valid && tail_mask==3 &&
                     saved_addr[17:1]==tail_addr[17:1] && saved_addr[0]!=tail_addr[0];
    wire use_bios = initialized && !block_request && !pending && bios_req;
    wire do_write = initialized && (take_block ? (block_wr || block_fill) :
                                    pending ? |saved_mask : bios_write);
    wire scalar_read = ras && old_ras && rd && !old_rd;
    wire scalar_write = ras && old_ras && (|wr) && !old_wr;
    assign ram_ce1_n = 1'b1;
    assign ram_dq = drive ? dq_out : 16'hzzzz;
    assign wait_cpu = tail_valid || (pending && !posted);
    // Keep the write interlock asserted through bus turnaround. Ending
    // a background read must not interrupt a concurrent SDRAM fetch.
    assign block_store = block_wr || block_fill || (is_block && writing && state!=IDLE);
    assign block_busy = block_request || (is_block && state!=IDLE);

    // One posted full-word write and one interlocked successor.
    // The pin sequencer owns its payload after the IDLE launch edge.
    // Reads keep their entry through RELEASE. A simultaneous enqueue
    // and launch replaces the consumed head without dropping a strobe.
    wire push = initialized && (scalar_read || scalar_write);
    wire launch = initialized && ram_clk && state==IDLE &&
                  pending && !take_block && |saved_mask;
    wire retire_read = ram_clk && state==RELEASE && !is_block &&
                       !is_bios && !writing && initialized;
    always @(posedge clk or negedge reset_n) begin
        if(!reset_n) begin
            pending<=0; posted<=0; tail_valid<=0;
            old_ras<=0; old_rd<=0; old_wr<=0;
            saved_addr<=0; saved_data<=0; saved_mask<=0;
            tail_addr<=0; tail_data<=0; tail_mask<=0;
        end else begin
            old_ras<=ras; old_rd<=rd; old_wr<=|wr;
            if(launch || retire_read) begin
                pending<=0; posted<=0; tail_valid<=0;
                if(tail_valid && !pack_pair) begin
                    pending<=1; posted<=tail_mask==3;
                    saved_addr<=tail_addr; saved_data<=tail_data; saved_mask<=tail_mask;
                end
            end
            if(push) begin
                if(!pending || launch || retire_read) begin
                    pending<=1;
                    posted<=scalar_write && wr==3 && !block_request;
                    saved_addr<=addr; saved_data<=wdata;
                    saved_mask<=scalar_write ? wr : 2'b00;
                end else begin
                    tail_valid<=1; tail_addr<=addr; tail_data<=wdata;
                    tail_mask<=scalar_write ? wr : 2'b00;
                end
            end
        end
    end
`ifdef SIM
    always @(posedge clk) if(reset_n) begin
        if(push && (tail_valid || (pending && !posted && !launch && !retire_read)))
            $fatal(1,"VRAM scalar queue overflow");
        if(tail_valid && !(pending && posted)) $fatal(1,"bad VRAM queue");
        if(launch && pack_pair && saved_mask!=3) $fatal(1,"partial burst");
    end
`endif

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            ram_ce0_n<=1; ram_adv_n<=1; ram_we_n<=1; ram_oe_n<=1;
            ram_lb_n<=1; ram_ub_n<=1; ram_clk<=0; ram_cre<=0;
            drive<=0; ram_a<=0; dq_out<=0;
            state<=CONFIGURE; initialized<=0; tick<=0; column<=0;
            lower<=0; is_block<=0; writing<=0;
            is_bios<=0; bios_done<=0; bios_q<=0; single_data<=0; second_word<=0; two_words<=0;
            block_ack<=0; rdata<=0; block_q<=0;
            got_word<=0; got_low<=0;
        end else if (state==CONFIGURE) begin
            // The board power timer runs before reset_n. Set BCR via
            // A[19:18]=10, keeping the opcode driven past WE# and CE#.
            tick<=tick+1'b1;
            case (tick)
                0: begin ram_cre<=1; ram_a<=6'b001000; dq_out<=BCR; drive<=1; end
                2: begin ram_ce0_n<=0; ram_adv_n<=0; end
                4: ram_we_n<=0;
                6: ram_adv_n<=1;
                16: begin ram_we_n<=1; ram_ce0_n<=1; end
                19: begin ram_cre<=0; drive<=0; ram_a<=0; end
                24: begin state<=IDLE; tick<=0; end
                default: ;
            endcase
        end else begin
            // Pins are launched at falling edges. On rising edges the
            // FPGA samples read data and the chip captures write data.
            ram_clk<=~ram_clk;
            bios_done<=0;
            block_ack<=0;
            got_word<=0;
            if (got_word) begin
                if (is_bios) bios_q<=dq_in;
                else if (!is_block) rdata<=dq_in;
                else if (!got_low) block_q[31:16]<=dq_in;
                else begin
                    block_q[15:0]<=dq_in;
                    block_ack<=1;
                end
            end
            if (ram_clk) begin
                case (state)
                    IDLE: if (!initialized || block_request || pending || bios_req) begin
                        // First array read after configuration is discarded.
                        is_block<=initialized && take_block;
                        is_bios<=use_bios;
                        single_data<=use_bios ? bios_data :
                                     (pack_pair && saved_addr[0] ? tail_data : saved_data);
                        second_word<=saved_addr[0] ? saved_data : tail_data;
                        two_words<=pack_pair;
                        writing<=do_write;
                        ram_we_n<=!do_write;
                        {ram_ub_n,ram_lb_n}<=initialized && !take_block && pending &&
                                    |saved_mask ? ~saved_mask : 2'b00;
                        ram_adv_n<=0; ram_ce0_n<=0; drive<=1;
                        if (!initialized) begin
                            ram_a<=0; dq_out<=0; column<=0;
                        end else if (take_block) begin
                            ram_a<={4'b0,block_addr[17:16]};
                            dq_out<={block_addr[15:1],1'b0};
                            column<={block_addr[5:1],1'b0};
                        end else if (use_bios) begin
                            ram_a<={4'b0001,bios_addr[17:16]};
                            dq_out<=bios_addr[15:0]; column<=0;
                        end else begin
                            ram_a<={4'b0,saved_addr[17:16]};
                            dq_out<={saved_addr[15:1],saved_addr[0] && !pack_pair}; column<=0;
                        end
                        state<=ADDRESS;
                    end
                    ADDRESS: begin
                        ram_adv_n<=1;
                        tick<=1;
                        state<=WAITING;
                    end
                    WAITING: begin
                        // Address edge is 0. Word zero appears after
                        // edge 4 and transfers on edge 5 (LC=4).
                        tick<=tick+1'b1;
                        if (tick==1) drive<=writing;
                        if (tick==2) ram_oe_n<=writing;
                        if (tick==4) begin
                            dq_out<=is_block ? block_pipe[31:16] : single_data;
                            lower<=block_pipe[15:0];
                            state<=TRANSFER;
                        end
                    end
                    TRANSFER: if (writing) begin
                        if (!is_block) dq_out<=second_word;
                        else if (column[0]) dq_out<=lower;
                        else begin
                            dq_out<=block_pipe[31:16];
                            lower<=block_pipe[15:0];
                        end
                    end
                    RELEASE: begin
                        bios_done<=is_bios;
                        ram_ce0_n<=1; ram_we_n<=1; ram_oe_n<=1;
                        ram_ub_n<=1; ram_lb_n<=1;
                        state<=RECOVER;
                    end
                    RECOVER: begin
                        drive<=0; initialized<=1; state<=IDLE;
                    end
                    default: ;
                endcase
            end else if (state==TRANSFER) begin
                if (!writing) begin
                    got_word<=1;
                    got_low<=column[0];
                end else if (is_block && !column[0]) begin
                    // Entire pair has been accepted. The low word is
                    // held in lower while the next shift address settles.
                    block_ack<=1;
                end
                column<=column+1'b1;
                // A 64-word aligned window is well within the die's row.
                // At 50 MHz a maximum transaction is below 1.4 us.
                if (is_block ? &column : (!two_words || column[0])) state<=RELEASE;
            end
        end
    end
endmodule
