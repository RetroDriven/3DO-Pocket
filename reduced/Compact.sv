module Compact (
    input wire CLK, VCLK, CLK_MEM, RST_N, PAL, dsp_stall_mode,
    input wire disable_hinterp, disable_vinterp,
    input wire [3:0] BRAM1_OFFS,
    // The main DRAM and external VRAM share these external bus signals.
    output wire [23:2] LA, RA,
    output wire LRAS0_N, LRAS2_N, LRAS3_N, RRAS0_N, RRAS2_N, RRAS3_N,
    output wire [3:0] LCODE, RCODE,
    output wire [1:0] LWE_N, RWE_N,
    output wire [31:0] mem_write,
    input wire [31:0] dram_read, vram_read,
    output wire [1:0] ext_lwe, ext_rwe,
    output wire ext_lrd, ext_rrd, MCLK_CE,
    input wire mem_wait, rom_wait,
    // VRAM serial/parallel transfer interface
    output wire [17:0] block_la, block_ra,
    output wire [63:0] block_write,
    output wire block_lwr, block_rwr, block_lrd, block_rrd, block_fill, block_rfill,
    input wire [63:0] block_read,
    input wire block_lvalid, block_rvalid,
    // ROM, NVRAM and pad
    output wire [19:0] PA,
    input wire [31:0] PDI,
    output wire [7:0] PDO,
    output wire watchdog_out,
    output wire ROM_SEL, ROMCS_N, SRAMW_N, SRAMR_N,
    input wire PBDIN,
    output wire PBDOUT, PBCLK,
    input wire [15:0] cd_data,
    input wire cd_wr, cd_data_en, cd_info_en, disc_error, disc_present,
    output wire [31:0] disc_req,
    output wire disc_req_en, disc_reset_n, audio_strobe,
    output wire [23:0] RGB,
    output wire HS_N, VS_N, HBLK_N, VBLK_N, DCLK, FIELD,
    output wire [15:0] AUDIOL, AUDIOR,
    output wire [31:0] dbg_pc, dbg_addr, dbg_ir, dbg_first, dbg_prev, dbg_steps,
    output wire [7:0] dbg_state, dbg_flags,
    output wire post_valid,
    output wire [31:0] post_cause,post_addr,post_want,post_got,post_code
);
    bit phase;
    always @(posedge CLK) phase <= ~phase;
    wire CE_R = phase, CE_F = ~phase;
    reg PON, PAUSE;
    wire ready_l, ready_r;
    always @(posedge CLK) begin
        if (!RST_N) begin
            PON <= 1'b1;
            PAUSE <= 1'b0;
        end else begin
            if (CE_R) PON <= 1'b0;
            if (CE_F) PAUSE <= rom_wait | mem_wait | !ready_l | !ready_r;
        end
    end
    // VE starts lines on the independent Pocket video clock. Keep the
    // CLIO and MADAM dot counters advancing during the PSRAM transfer
    // so SPORT can request the next line before horizontal reset.
    // CPU memory waits and both lanes' acknowledgement logic are unchanged.
    wire VCE_RAW, ACLK_CE;
    wire VCE = VCE_RAW;
    CEGen vce_gen (.CLK(CLK), .RST_N(1'b1), .IN_CLK(50000000), .IN_CE(1'b1), .OUT_CLK(24545400), .CE(VCE_RAW));
    CEGen ace_gen (.CLK(CLK), .RST_N(1'b1), .IN_CLK(50000000), .IN_CE(1'b1), .OUT_CLK(16934400), .CE(ACLK_CE));

    wire CPU_PAGE;
    wire LCAS_N, RCAS_N, LOE_N, ROE_N, LDSF, RDSF, LSC, RSC, LQSF, RQSF;
    // CLUT transfers assert both OE pins at row start. Ordinary
    // previous/current pixel fetches have separate RAS cycles.
    wire list_read = !CPU_PAGE && !LOE_N && !ROE_N;
    wire [31:0] vram_q, S;
    wire [7:0] CDDI, CDDO;
    wire CDEN_N, CDCMD_N, CDHWR_N, CDHRD_N, CDRST_N, CDSTEN_N, CDDTEN_N, CDMDCHG;

    P3DO p3do (
        .EN(1'b1), .DSP_PAUSE(PAUSE & dsp_stall_mode),
        .DI((!LRAS0_N || !RRAS0_N) ? vram_q : dram_read), .DO(mem_write),
        .HINTREPOL_DISABLE(disable_hinterp), .VINTREPOL_DISABLE(disable_vinterp),
        .SCRN_EN(3'b111), .DBG_EXT(8'h0f), .*
    );
    P3DO_CDROM cdrom (
        .CLK(CLK), .RST_N(RST_N), .EN(1'b1), .CE(CE_R),
        .CDDI(CDDO), .CDDO(CDDI), .CDEN_N(CDEN_N), .CDCMD_N(CDCMD_N),
        .CDHWR_N(CDHWR_N), .CDHRD_N(CDHRD_N), .CDRST_N(CDRST_N),
        .CDSTEN_N(CDSTEN_N), .CDDTEN_N(CDDTEN_N), .CDMDCHG(CDMDCHG),
        .CDD_DATA(cd_data), .CDD_WR(cd_wr), .CDD_DTEN(cd_data_en),
        .CDD_DIEN(cd_info_en), .TRAY_OPEN(!disc_present),
        .DISC_REQ(disc_req), .DISC_REQ_EN(disc_req_en),
        .DISC_RESET_N(disc_reset_n), .DISC_ERROR(disc_error)
    );

    // The VRAM lane returns the same scalar decode used by the internal RAM.
    // A macro allows a stock-memory control build without changing the RTL.
`ifdef STOCK_VRAM
    localparam USE_FAST = 1;
`else
    localparam USE_FAST = 0;
`endif
    localparam [3:0] BRAM4_OFFS=4'h0, BRAM2_OFFS=4'h4;
    wire external_l, external_r;
    assign ext_lwe = external_l ? ~LWE_N : 2'b00;
    assign ext_rwe = external_r ? ~RWE_N : 2'b00;
    assign ext_lrd = external_l & ~LOE_N;
    assign ext_rrd = external_r & ~ROE_N;
    wire [31:0] ld, rd;
    assign block_write = {ld[31:16],rd[31:16],ld[15:0],rd[15:0]};
    P3DO_VRAM #(.USE_BRAM(USE_FAST), .POCKET_FAST(!USE_FAST)) vram_l (
        .EXTERNAL_ADDR(external_l),
        .CLK(CLK), .CLK_MEM(CLK_MEM), .RST_N(RST_N),
        .CPU_PAGE(CPU_PAGE), .LIST_READ(list_read),
        .A(LA[19:2]), .D(mem_write[31:16]), .Q(vram_q[31:16]),
        .RAS_N(LRAS0_N), .CAS_N(LCAS_N), .WE_N(LWE_N), .OE_N(LOE_N), .DSF1(LDSF),
        .SC(LSC), .SE_N(1'b0), .SQ(S[31:16]), .QSF(LQSF), .RDY(ready_l),
        .EQ(vram_read[31:16]), .ESADDR(block_la), .ESDATA(ld),
        .ESWR(block_lwr), .ESRD(block_lrd), .ESFW(block_fill),
        .ESQ({block_read[63:48],block_read[31:16]}), .ESTE(block_lvalid),
        .BRAM4_OFFS(BRAM4_OFFS), .BRAM2_OFFS(BRAM2_OFFS), .BRAM1_OFFS(BRAM1_OFFS),
        .DBG_WAIT_CNT()
    );
    P3DO_VRAM #(.USE_BRAM(USE_FAST), .POCKET_FAST(!USE_FAST)) vram_r (
        .EXTERNAL_ADDR(external_r),
        .CLK(CLK), .CLK_MEM(CLK_MEM), .RST_N(RST_N),
        .CPU_PAGE(CPU_PAGE), .LIST_READ(list_read),
        .A(RA[19:2]), .D(mem_write[15:0]), .Q(vram_q[15:0]),
        .RAS_N(RRAS0_N), .CAS_N(RCAS_N), .WE_N(RWE_N), .OE_N(ROE_N), .DSF1(RDSF),
        .SC(RSC), .SE_N(1'b0), .SQ(S[15:0]), .QSF(RQSF), .RDY(ready_r),
        .EQ(vram_read[15:0]), .ESADDR(block_ra), .ESDATA(rd),
        .ESWR(block_rwr), .ESRD(block_rrd), .ESFW(block_rfill),
        .ESQ({block_read[47:32],block_read[15:0]}), .ESTE(block_rvalid),
        .BRAM4_OFFS(BRAM4_OFFS), .BRAM2_OFFS(BRAM2_OFFS), .BRAM1_OFFS(BRAM1_OFFS),
        .DBG_WAIT_CNT()
    );
endmodule

