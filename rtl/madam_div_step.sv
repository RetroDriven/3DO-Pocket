// MADAM only consumes quotient[47:16]. With positive remainder semantics
// the lower 16 dividend bits never affect floor(n / abs(d)) >>> 16.
// For n<0, floor(n / D) = ~floor((~n) / D), D>0.
// For d<0 the WHOLE quotient is negated. Keep the partial remainder to
// account for the carry into bit 16 from negating the omitted low bits.
module madam_div_step (
    input wire clk, reset_n, start,
    input wire [63:0] numer,
    input wire [31:0] denom,
    output wire [31:0] result,
    output reg valid
);
    reg [31:0] den, rem;
    reg [47:0] dividend;
    reg [31:0] q;
    reg [3:0] left;
    reg neg_n, neg_d;
    reg [15:0] low;
    // Four restoring steps per system cycle. The remainder is always
    // smaller than den, so the extra subtraction bit is the borrow.
    reg [31:0] next_r;
    reg [3:0] digit;
    reg [33:0] diff;
    integer i;
    always @* begin
        next_r = rem;
        for (i=3; i>=0; i=i-1) begin
            diff = {1'b0,next_r,dividend[44+i]} - {2'b00,den};
            digit[i] = ~diff[33];
            next_r = diff[33] ? {next_r[30:0],dividend[44+i]} : diff[31:0];
        end
    end
    // q and rem are the division of the high 48 bits only. A negative
    // divisor requires knowing whether the full quotient's low 16 bits
    // are zero. The comparisons below recover that carry without another
    // four iterations.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            valid <= 1'b0;
            left <= 0;
            q <= 0;
            rem <= 0;
            dividend <= 0;
            den <= 0;
            neg_n <= 0;
            neg_d <= 0;
            low <= 0;
        end else if (start) begin
            den <= denom[31] ? (32'd0-denom) : denom;
            neg_n <= numer[63];
            neg_d <= denom[31];
            rem <= 0;
            dividend <= numer[63] ? ~numer[63:16] : numer[63:16];
            low <= numer[63] ? ~numer[15:0] : numer[15:0];
            q <= 0;
            left <= 12;
            valid <= 0;
        end else if (left != 0) begin
            dividend <= {dividend[43:0],4'b0};
            q <= {q[27:0],digit};
            rem <= next_r;
            left <= left - 1'b1;
            if (left == 1) valid <= 1;
        end
    end
    // Let U = floor(|adjusted numerator| / D). Its low 16 quotient bits
    // are zero iff (rem*65536 + low) < D. They are all ones iff the
    // difference from D*65536 is <= D. These are the two carry cases.
    wire [47:0] tail = {rem,low};
    wire low_zero = tail < {16'd0,den};
    wire low_ones = tail >= ({den,16'd0} - {16'd0,den});
    wire [31:0] posq = neg_n ? ~q : q;
    wire carry = neg_n ? low_ones : low_zero;
    assign result = den == 0 ? 32'hffffffff : neg_d ? ~posq + {31'b0,carry} : posq;
endmodule
