// Translate the 3DO encoder's *levels* into the APF scaler's events.
// All outputs advance together on the video clock. At NTSC dot 0 VS
// starts, at dot 11 HS ends, then active video begins at dot 74.
module boot_video(
    input wire vclk,run,hs_n,vs_n,hblk_n,vblk_n,dclk,
    input wire [23:0] rgb,
    output reg [23:0] pixels,
    output reg de,skip,vs,hs
);
    reg [2:0] running=0;
    reg prev_h=0,prev_v=0,frame=0;
    wire start_frame=prev_v && !vs_n;
    wire active=frame && hblk_n && vblk_n;
    always @(posedge vclk) begin
        running<={running[1:0],run};
        prev_h<=running[2] && hs_n;
        prev_v<=running[2] && vs_n;
        if(!running[2]) begin
            frame<=0;
            pixels<=0;
            de<=0;
            skip<=0;
            vs<=0;
            hs<=0;
        end else begin
            if(start_frame) frame<=1;
            vs<=start_frame;
            hs<=frame && hs_n && !prev_h;
            de<=active;
            skip<=active && !dclk;
            pixels<=active ? rgb : 24'b0;
        end
    end
endmodule
