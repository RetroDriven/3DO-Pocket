// APF scaler switching. A DE falling edge selects a slot for the next
// frame. Keep the tag and the number of active lines in lockstep even when
// the user changes settings during a scan. Slot 0 is the power-on default.
module screen_mode(
    input wire vclk,
    input wire [1:0] requested,
    input wire native_video,
    input wire [23:0] in_rgb,
    input wire in_vs,in_hs,in_de,in_skip,
    output reg [23:0] video_rgb=0,
    output reg video_vs=0,video_hs=0,video_de=0,video_skip=0
);
    reg [1:0] meta=0,sync_value=0,stable=0;
    reg [1:0] announced=0,active=0;
    reg [7:0] row=0;
    reg was_de=0;
    wire visible=in_de && (!active[1] || (row>=20 && row<218));
    always @(posedge vclk) begin
        meta<=requested;
        sync_value<=meta;
        stable<=sync_value;
        if(in_vs)begin
            row<=0;
            active<=announced;
            if(!native_video) announced<=0;
            else if(stable==sync_value)announced<=stable;
        end else if(was_de && !in_de)row<=row+1'b1;
        was_de<=in_de;
        video_vs<=in_vs;
        video_hs<=in_hs;
        video_de<=visible;
        video_skip<=visible && in_skip;
        if(visible)video_rgb<=in_rgb;
        else if(video_de && !in_vs && !in_hs)video_rgb<={9'd0,announced,13'd0};
        else video_rgb<=0;
    end
endmodule

