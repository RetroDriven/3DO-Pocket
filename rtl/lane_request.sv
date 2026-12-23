// The scalar bus originates in the 50 MHz domain. Present a coherent
// registered copy to the 100 MHz lane, and request the 3DO stall on the
// original strobe. These PLL outputs are synchronous and fully timed.
module lane_request (
    input wire clk, reset_n,
    input wire ras,rd,
    input wire [1:0] wr,
    input wire [17:0] addr,
    input wire [15:0] data_in,
    output reg ras_q,rd_q,
    output reg [1:0] wr_q,
    output reg [17:0] addr_q,
    output reg [15:0] data_q,
    output wire stall_now
);
    wire request = ras && ras_q && ((rd && !rd_q) || ((^wr) && !(|wr_q)));
    reg stretch;
    // Full-word writes have a second queue entry for backpressure.
    // Reads and byte writes retain the early stall.
    // PAUSE is sampled only on CE_F. Once the buffered strobe is visible
    // to the PSRAM controller, its wait_cpu takes over until completion.
    assign stall_now = request || stretch;
    always @(posedge clk or negedge reset_n) begin
        if(!reset_n) begin
            ras_q<=0; rd_q<=0; wr_q<=0; addr_q<=0; data_q<=0; stretch<=0;
        end else begin
            ras_q<=ras; rd_q<=rd; wr_q<=wr;
            addr_q<=addr; data_q<=data_in; stretch<=request;
        end
    end
endmodule
