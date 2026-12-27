// Big-endian retail (1 MiB) or Opera Boot (128 KiB). Writes are allowed only during startup.
// CLK and CLK_MEM are related PLL outputs. Bridge writes use a Gray FIFO.
module pocket_bios (
    input wire power_ok, bridge_clk, bridge_wr,
    input wire [31:0] bridge_addr, bridge_wr_data,
    input wire clk, mem_clk, mem_ready, run, rom_cs, kanji,
    input wire [19:0] pa,
    output reg image_error = 0,
    output reg loaded = 0,
    output wire rom_wait,
    output wire [31:0] rom_q,
    output reg [1:0] req = 0,
    output reg write_op = 0,
    output reg [17:0] addr,
    output reg [31:0] data,
    input wire [1:0] done,
    input wire [31:0] read_data,
    output wire [18:0] dbg_received,dbg_committed,
    output reg [31:0] dbg_file=0,
    output reg [1:0] dbg_fault=0
);
    // Sequential addresses only. Never release the CPU on a short,
    // out-of-order, duplicated or overflowing BIOS transfer.
    reg [18:0] received=0;
    reg [31:0] fifo [0:63];
    reg [6:0] wr_gray=0, rd_gray=0;
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [6:0] rg1=0,rg2=0,wg1=0,wg2=0;
    reg [18:0] committed=0;
    assign dbg_received=received;
    wire full = wr_gray=={~rg2[6:5],rg2[4:0]};
    function automatic [6:0] gray(input [6:0] x);
        gray=x^(x>>1);
    endfunction
    // APF may stream the two optional slots in either order. Ignore the
    // retail file once Opera starts. If retail came first, allow Opera
    // to replace it from word zero only after a full 1 MiB transfer.
    // Both sizes are multiples of the 128-count FIFO pointer period.
    wire retail_window = bridge_addr[31:20]==12'h100;
    wire opera_window = bridge_addr[31:17]==15'h0808;
    reg retail_first=0, opera_started=0;
    wire replace_retail = opera_window && retail_first && !opera_started;
    wire transfer = opera_window || (retail_window && !opera_started);
    wire order_ok = replace_retail ? received==19'd262144 && bridge_addr[19:0]==0 :
                    !received[18] && bridge_addr[19:0]=={received[17:0],2'b00};
    always @(posedge bridge_clk) begin
        rg1<=rd_gray; rg2<=rg1;
        if(!power_ok) begin
            image_error<=0;
            received<=0; retail_first<=0; opera_started<=0;
            dbg_file<=0;
            dbg_fault<=0;
            wr_gray<=0;
        end else if(bridge_wr && transfer) begin
            if (full || !order_ok)
            begin
                image_error<=1;
                if(!image_error) dbg_fault<=full ? 2'd1:2'd2;
            end else begin
                if(opera_window) opera_started<=1;
                else retail_first<=1;
                if(received==0 || replace_retail) dbg_file<=bridge_wr_data;
                fifo[received[5:0]]<=bridge_wr_data;
                received<=replace_retail ? 19'd1 : received+1'b1;
                wr_gray<=gray(received[6:0]+1'b1);
            end
        end
    end
    // These flags are monotonic for the lifetime of this configuration.
    // Only the first accepted slot determines the initial write length.
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg op1=0, op2=0, ret1=0, ret2=0;
    reg opera_done=0, retail_done=0;
    assign dbg_committed=op2 ? {1'b0,committed[17:0]} : committed;
    reg [31:0] head;
    always @(posedge mem_clk) begin
        op1<=opera_started; op2<=op1; ret1<=retail_first; ret2<=ret1;
        wg1<=wr_gray; wg2<=wg1;
        head<=fifo[committed[5:0]];
    end

    // One-word cache. Hold the captured address until both halfwords
    // have returned, including when one chip has outstanding VRAM work.
    reg [17:0] tag, request_addr;
    reg [31:0] cache;
    reg valid=0, get=0;
    wire hit=valid && tag==pa[19:2];
    wire miss=rom_cs && !kanji && !hit;
    assign rom_wait=run && (miss || get);
    assign rom_q=kanji ? 32'hffffffff : cache;
    reg complete=0;
    always @(posedge clk) begin
        if (!run) begin
            get<=0;
            valid<=0;
        end else if (get && complete) begin
            cache<=read_data;
            tag<=request_addr;
            valid<=1;
            get<=0;
        end else if (!get && !complete && miss) begin
            get<=1;
            request_addr<=pa[19:2];
        end
    end
    // Every transaction keeps its payload stable until the last lane
    // acknowledges. The FIFO advances only after the actual PSRAM write.
    reg refill=0;
    always @(posedge mem_clk) begin
        refill<=0;
        loaded<=opera_done || (retail_done && !op2);
        if(!get) complete<=0;
        if (!mem_ready) begin
            req<=0;
            complete<=0;
            loaded<=0; opera_done<=0; retail_done<=0;
            committed<=0;
            rd_gray<=0;
            write_op<=0;
        end else if (|req) begin
            req<=req & ~done;
            if ((req & ~done)==0) begin
                if (write_op) begin
                    rd_gray<=gray(committed[6:0]+1'b1);
                    // A full retail transfer wraps the physical address
                    // to zero even if the next file is already queued.
                    committed<=committed+1'b1;
                    if(ret2 && !retail_done) begin
                        if(&committed[17:0]) retail_done<=1;
                    end else if(&committed[14:0]) opera_done<=1;
                    refill<=1;
                end else complete<=1;
            end
        end else if (mem_ready && !refill) begin
            if(!opera_done && wg2!=rd_gray) begin
                req<=3;
                write_op<=1;
                addr<=committed[17:0];
                data<=head;
            end else if(loaded && get && !complete) begin
                req<=3;
                write_op<=0;
                // Mirror the short image, never expose uninitialized PSRAM.
                addr<=opera_done ? {3'b0,request_addr[14:0]} : request_addr;
            end
        end
    end
endmodule
