// Passive observer for the BIOS POST failure record seen on the ARM bus.
// Capture stores at issue, without relying on functioning main memory.
// Only accept the ordered 5-word block from the observed failure routine.
module post_capture (
    input wire CLK, RST_N, write_strobe,
    input wire [31:0] bus_addr,bus_data,pc,ir,
    output reg valid=0,
    output reg [31:0] cause=0,address=0,expected=0,observed=0,code=0
);
    reg strobe=0;
    reg [31:0] addr_q=0,data_q=0,pc_q=0,ir_q=0;
    reg [2:0] next_word=0;
    always @(posedge CLK) begin
        strobe<=write_strobe;
        addr_q<=bus_addr;
        data_q<=bus_data;
        pc_q<=pc;
        ir_q<=ir;
        if(!RST_N) begin
            strobe<=0;
            valid<=0;
            next_word<=0;
            cause<=0;
            address<=0;
            expected<=0;
            observed<=0;
            code<=0;
        end else if(strobe && !valid) begin
            if(pc_q==32'h0300027c && ir_q==32'he90d001f) begin
                case(addr_q)
                  32'h0000ffec: begin cause<=data_q;next_word<=1;end
                  32'h0000fff0: if(next_word==1) begin address<=data_q;next_word<=2;end
                  32'h0000fff4: if(next_word==2) begin expected<=data_q;next_word<=3;end
                  32'h0000fff8: if(next_word==3) begin observed<=data_q;next_word<=4;end
                  32'h0000fffc: if(next_word==4) begin code<=data_q;valid<=1;end
                  default: next_word<=0;
                endcase
            end else next_word<=0;
        end
    end
endmodule
