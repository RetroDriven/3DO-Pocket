// 32 KiB NVRAM. Four independent byte arrays implement a 32-bit APF
// port and the byte-wide 3DO port. Neither port clears memory on reset.
module save_byte (
    input wire host_clk, host_we, clk, cpu_we,
    input wire [12:0] host_addr, cpu_addr,
    input wire [7:0] host_data, cpu_data,
    output reg [7:0] host_q, cpu_q
);
    (* ramstyle = "M10K, no_rw_check" *) reg [7:0] mem [0:8191];
    always @(posedge host_clk) begin
        if (host_we) mem[host_addr]<=host_data;
        host_q<=mem[host_addr];
    end
    always @(posedge clk) begin
        if (cpu_we) mem[cpu_addr]<=cpu_data;
        cpu_q<=mem[cpu_addr];
    end
endmodule

module pocket_save (
    input wire power_ok, bridge_clk, bridge_wr, start,
    input wire [31:0] bridge_addr, bridge_wr_data,
    output wire [31:0] host_q,
    output reg ready=0, error=0,
    input wire clk, run, mclk_ce, cpu_write,
    input wire [19:0] pa,
    input wire [7:0] pdo,
    output reg [7:0] cpu_q
);
    // Blank linked-memory volume. Block size 1 byte, root at 132,
    // one free extent at 152. Preserve every nonblank full image.
    function automatic [31:0] blank(input [12:0] word_index);
        case(word_index)
            0: blank=32'h015a5a5a;
            1: blank=32'h5a5a0200;
            10: blank=32'h4e565241;
            11: blank=32'h4d000000;
            18: blank=32'hffffffff;
            19,23: blank=1;
            20: blank=32768;
            21: blank=32'hfffffffe;
            25,39,40: blank=132;
            33: blank=32'h855a02b6;
            34,35: blank=152;
            36,37,42: blank=20;
            38: blank=32'h7aa565bd;
            41: blank=32616;
            default: blank=0;
        endcase
    endfunction
    reg [13:0] count=0;
    reg [12:0] index=0;
    reg all_ff=1, all_zero=1, formatting=0;
    wire host_wr=bridge_wr && bridge_addr[31:15]==17'h04000 && !ready && !formatting;
    always @(posedge bridge_clk) begin
        if(!power_ok) begin
            count<=0; index<=0; ready<=0; error<=0;
            all_ff<=1; all_zero<=1; formatting<=0;
        end else if (host_wr) begin
            if(count[13] || {count[12:0],2'b0}!=bridge_addr[14:0]) error<=1;
            count<=count+1'b1;
            all_ff<=all_ff && (&bridge_wr_data);
            all_zero<=all_zero && !(|bridge_wr_data);
        end else if(formatting) begin
            index<=index+1'b1;
            if(&index) begin formatting<=0; ready<=1; end
        end else if(start && !ready && !error) begin
            if(count!=0 && count!=8192) error<=1;
            else if(all_zero || all_ff) formatting<=1;
            else ready<=1;
        end
    end
    wire [31:0] host_d=formatting ? blank(index) : bridge_wr_data;
    wire [31:0] cpu_word;
    reg [1:0] lane;
    always @(posedge clk) lane<=pa[3:2];
    always @* case(lane)
        0:cpu_q=cpu_word[31:24];
        1:cpu_q=cpu_word[23:16];
        2:cpu_q=cpu_word[15:8];
        default:cpu_q=cpu_word[7:0];
    endcase
    genvar i;
    generate for(i=0;i<4;i=i+1) begin : bytes
        save_byte ram(.host_clk(bridge_clk),.clk(clk),
            .host_we(host_wr || formatting),.host_addr(formatting ? index : bridge_addr[14:2]),
            .host_data(host_d[31-i*8 -: 8]),.host_q(host_q[31-i*8 -: 8]),
            .cpu_we(run && mclk_ce && cpu_write && pa[3:2]==i),
            .cpu_addr(pa[16:4]),.cpu_data(pdo),.cpu_q(cpu_word[31-i*8 -: 8]));
    end endgenerate
endmodule
