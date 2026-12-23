module sdram
(
	inout  reg [15: 0] SDRAM_DQ,   // 16 bit bidirectional data bus
	output reg [12: 0] SDRAM_A,    // 13 bit multiplexed address bus
	output reg         SDRAM_DQML, // byte mask
	output reg         SDRAM_DQMH, // byte mask
	output reg [ 1: 0] SDRAM_BA,   // two banks
	output             SDRAM_nCS,  // a single chip select
	output reg         SDRAM_nWE,  // write enable
	output reg         SDRAM_nRAS, // row address select
	output reg         SDRAM_nCAS, // columns address select
	output             SDRAM_CLK,
	output             SDRAM_CKE,

	// cpu/chipset interface
	input              forward_clk,
	input              init,			// init signal after FPGA config to initialize RAM
	input              clk,			// sdram is accessed at up to 128MHz
	input              sync,			//

	input      [22: 2] laddr,
	input      [ 1: 0] lwe,
	input [1:0]        lras,
	input      [ 3: 0] lcode,
	input      [22: 2] raddr,
	input      [ 1: 0] rwe,
	input [1:0]        rras,
	input      [ 3: 0] rcode,
	
	input      [31: 0] din,
	output     [31: 0] dout,
	
	output wire        ready, read_busy,
	input              rfs

`ifdef DEBUG
	                   ,
	output [1:0] dbg_ctrl_bank,
	output [1:0] dbg_ctrl_cmd,
	output       dbg_ctrl_we,
	output       dbg_ctrl_rfs,
	
	output       dbg_data_read,
	output       dbg_out_read,
	output       dbg_out_bank,
	
	output reg [15: 0] dbg_sdram_d,
	
	output reg [31: 0] dbg_no_refresh,
	output reg [23:0] dbg_numrfs_in_64ms,
	
	output reg [21:11] dbg_open_lpage,dbg_open_rpage,
	output reg         dbg_cross_page,
	output reg         dbg_hook
`endif
);

	localparam RASCAS_DELAY = 3'd2;
    // AS4C32M16MSA-6BIN, sequential burst 1, CL3, single writes.
    localparam [12:0] MODE = 13'h230;
    // host_go cannot assert until the >327 us PLL guard has elapsed
    // AND the BIOS and save are loaded. During that time send only NOP.
    reg [6:0] startup=0;
    reg init_done=0;
    assign ready=init_done;
    always @(posedge clk) begin
        if(init) begin startup<=0; init_done<=0; end
        else if(!init_done) begin
            startup<=startup+1'b1;
            if(startup==95) init_done<=1;
        end
    end

    localparam CTRL_IDLE = 2'd0;
	localparam CTRL_RAS = 2'd1;
	localparam CTRL_CAS = 2'd2;
	localparam CTRL_PRE = 2'd3;
	
	typedef struct packed
	{
		bit [ 1:0] CMD;	//command
		bit [ 1:0] BANK;	//bank


		bit        RD;		//read	
		bit        WE;		//write enable

		bit        RFS;	//refresh	
	} state_t;
	state_t state[6];

    // Capture both candidate payloads beside the existing command stage.
    // This separates MADAM address decode from the RAS/CAS lane mux.
    // No extra SDRAM command or read-response cycle is inserted.
    (* preserve *) reg [22:2] left_q, right_q;
    (* preserve *) reg [31:0] write_q;
    (* preserve *) reg [1:0] lbe_q, rbe_q;
    always @(posedge clk) begin
        left_q <= laddr;
        right_q <= raddr;
        write_q <= din;
        lbe_q <= lwe;
        rbe_q <= rwe;
    end
	reg [ 3: 0] st_num;
	
//	reg rfs_old;
	always @(posedge clk) begin
		reg sync_old;
		
		sync_old <= sync;
		if (!init_done) begin
			st_num <= 4'd8;
		end else begin
			if (st_num < 4'd8) st_num <= st_num + 4'd1;
			
			// A long PHASE1 stall (for example, a VRAM fill) can leave
            // the slot counter parked at 8. Re-enter PHASE2 at slot 5
            // on release so both ACTs precede the next instruction fetch.
            if (!sync && sync_old && st_num == 4'd8) st_num <= 4'd5;
            else if (sync && !sync_old) begin
				st_num <= 4'd1;
			end
			
//			rfs_old <= rfs;
		end
	end
	
	// Capture the raw request fields on the same edge as the two
    // payloads. Decode from this short local register bank during the
    // existing command-to-output interval. Page state commits in time for
    // the next request. SDRAM strobes and read response cycles are unchanged.
    // Register each bank select before ORing. Saves one level on the
    // MADAM to memory-clock path without changing command latency.
    (* preserve *) reg [1:0] left_banks, right_banks;
    wire lras_q = |left_banks;
    wire rras_q = |right_banks;
    (* preserve *) reg init_done_q;
    (* preserve *) reg [3:0] lcode_q, rcode_q, st_num_q;

    reg lpage_opened = 0, rpage_opened = 0;
    reg lpage_opened_next, rpage_opened_next;
    state_t issue;
    always @(posedge clk) begin
        left_banks <= lras;
        right_banks <= rras;
        lcode_q <= lcode;
        rcode_q <= rcode;
        st_num_q <= st_num;
        init_done_q <= init_done;

        lpage_opened <= lpage_opened_next;
        rpage_opened <= rpage_opened_next;
    end
    always @* begin
        lpage_opened_next = lpage_opened;
        rpage_opened_next = rpage_opened;
        issue = '0;
		if(!init_done_q) begin
            lpage_opened_next=0;
            rpage_opened_next=0;
        end else begin
            if (lras_q && lcode_q == 4'h8 && st_num_q[2:0] == 3'd5) begin
				issue.CMD  = CTRL_RAS;
				issue.BANK = 2'd0;
				lpage_opened_next = 1;
			end
			if (rras_q && rcode_q == 4'h8 && st_num_q[2:0] == 3'd7) begin
				issue.CMD  = CTRL_RAS;
				issue.BANK = 2'd1;
				rpage_opened_next = 1;
			end
			if (lras_q && lcode_q == 4'h1 && st_num_q[2:0] == 3'd0 && lpage_opened) begin
				issue.CMD  = CTRL_CAS;
				issue.RD   = 1;
				issue.BANK = 2'd0;
			end
			if (rras_q && rcode_q == 4'h1 && st_num_q[2:0] == 3'd1 && rpage_opened) begin
				issue.CMD  = CTRL_CAS;
				issue.RD   = 1;
				issue.BANK = 2'd1;
			end
			if (lras_q && lcode_q == 4'h2 && (st_num_q[2:0] == 3'd2 || st_num_q[2:0] == 3'd6) && lpage_opened) begin
				issue.CMD  = CTRL_CAS;
				issue.WE   = 1;
				issue.BANK = 2'd0;
			end
			if (rras_q && rcode_q == 4'h2 && (st_num_q[2:0] == 3'd3 || st_num_q[2:0] == 3'd7) && rpage_opened) begin
				issue.CMD  = CTRL_CAS;
				issue.WE   = 1;
				issue.BANK = 2'd1;
			end
			if (lras_q && (lcode_q == 4'h4 || lcode_q == 4'hC) && st_num_q[2:0] == 3'd4) begin
				issue.CMD  = CTRL_RAS;
				issue.BANK = 2'd0;
				issue.RFS  = 1;
			end
			else if (!lras_q && !rras_q && (lcode_q == 4'h2) && st_num_q[2:0] == 3'd4) begin
				issue.CMD  = CTRL_RAS;
				issue.BANK = 2'd0;
				issue.RFS  = 1;
			end
			if (!lras_q && lpage_opened && st_num_q[2:0] == 3'd0) begin
				issue.CMD  = CTRL_PRE;
				issue.BANK = 2'd0;
				lpage_opened_next = 0;
			end
			if (!rras_q && rpage_opened && st_num_q[2:0] == 3'd1) begin
				issue.CMD  = CTRL_PRE;
				issue.BANK = 2'd1;
				rpage_opened_next = 0;
			end
		end
	end
	always @(posedge clk) begin
		state[1] <= issue;
		state[2] <= state[1];
		state[3] <= state[2];
		state[4] <= state[3];
		state[5] <= state[4];
	end
	
	wire [ 1:0] ctrl_cmd   = issue.CMD;
	wire [22:1] ctrl_addr  = issue.RFS ? 22'd0 :
                         {issue.BANK[0] ? right_q : left_q,1'b0};
	wire [15:0] ctrl_data  = st_num_q[0] ? write_q[15:0] : write_q[31:16];
//	wire        ctrl_rd    = issue.RD;
	wire        ctrl_we    = issue.WE;
	wire [ 1:0] ctrl_be    = st_num_q[0] ? rbe_q : lbe_q;
	wire [ 1:0] ctrl_bank  = issue.BANK;
	wire        ctrl_rfs   = issue.RFS;
	
    // AS4C32M16MSA CL3 starts driving at SDRAM edge READ+2, valid
    // by READ+3. With the inverted, phase-delayed forwarded clock,
    // use fabric edge 4 relative to the READ output register. The
    // next edge can already carry the other bank's data.
    (* useioff = 1 *) reg [15:0] read_pins;
    reg captured, captured_right;
    // A direct-mapped read buffer for repeated 32-bit DRAM fetches.
    // Both SDRAM commands still run. A matching word is available in
    // time for the original MADAM phase 2, with no extra wait period.
    // Cache only paired reads from matching physical rows and columns.
    // Every physical write invalidates its index, including DMA and
    // single-byte writes. A reset sweeps tags before enabling hits.
    (* ramstyle = "M10K, no_rw_check" *) reg [31:0] words [0:255];
    (* ramstyle = "MLAB, no_rw_check" *) reg [13:0] tags [0:255];
    reg [8:0] sweep=0;
    reg [11:0] row_l,row_r;
    reg [8:0] col;
    reg [13:0] tag_q;
    reg [31:0] word_q;
    reg [12:0] fill_tag;
    reg [7:0] fill_index;
    reg pair_read, fast_read;
    wire pair_now = state[1].RD && !state[1].BANK[0] && issue.RD &&
                    issue.BANK[0] && row_l==row_r && col==right_q[10:2];
    // Read the adjacent word in idle slots 2 and 3 of a stalled
    // paired read. Keep the normal pin reads on hits. Never cross
    // the open row and discard the prediction on every write.
    reg [8:0] next_col;
    reg [20:0] ahead_tag;
    reg [31:0] ahead_data;
    reg ahead_valid, ahead_start, ahead_second;
    reg [5:0] ahead_pipe;
    wire ahead_hit = ahead_valid && ahead_tag=={row_l,col};
    wire cache_match = pair_now && sweep[8] &&
                       (tag_q=={1'b1,row_l,col[8]} || ahead_hit);
    wire ahead_l = ahead_start && st_num_q==2 && ctrl_cmd==CTRL_IDLE;
    wire ahead_r = ahead_second && st_num_q==3 && ctrl_cmd==CTRL_IDLE;
    always @(posedge clk) begin
        if(init || !init_done) begin
            ahead_start<=0; ahead_second<=0; ahead_pipe<=0; ahead_valid<=0;
        end else begin
            ahead_start<=pair_now && !cache_match && !(&col) && st_num_q==1;
            ahead_second<=ahead_l;
            ahead_pipe<={ahead_pipe[4:0],ahead_l};
            if(issue.RD && !issue.BANK[0]) next_col<=left_q[10:2]+1'd1;
            if(ahead_start) ahead_tag<={row_l,next_col};
            if(ahead_pipe[4]) ahead_data[31:16]<=read_pins;
            if(ahead_pipe[5]) ahead_data[15:0]<=read_pins;
            if(ctrl_we || (pair_now && !cache_match)) ahead_valid<=0;
            else if(ahead_pipe[5]) ahead_valid<=1;
        end
    end
`ifdef SIM
    always @(posedge clk) if(init_done && !init) begin
        if(ahead_second && !ahead_r) $fatal(1,"unpaired lookahead");
        if((|ahead_pipe) && (ctrl_we || ctrl_rfs)) $fatal(1,"SDRAM turnaround");
    end
`endif
    wire fill_return = captured && captured_right && pair_read;
    wire [7:0] wr_index = !sweep[8] ? sweep[7:0] :
                          ctrl_we ? ctrl_addr[9:2] : fill_index;
    always @(posedge clk) begin
        if (init) sweep<=0;
        else if(!sweep[8]) sweep<=sweep+1'b1;
        if(ctrl_cmd==CTRL_RAS && !ctrl_rfs) begin
            if(!ctrl_bank[0]) row_l<=left_q[22:11];
            else row_r<=right_q[22:11];
        end
        col<=left_q[10:2];
        word_q<=words[left_q[9:2]];
        tag_q<=tags[left_q[9:2]];
        if(!sweep[8] || ctrl_we || fill_return)
            tags[wr_index]<=(!sweep[8] || ctrl_we) ? 14'b0 : {1'b1,fill_tag};
        if(fill_return && !ctrl_we) words[fill_index]<={dout[31:16],read_pins};
        if(!init_done || init || (captured && captured_right)) begin
            fast_read<=0;
            pair_read<=0;
        end else if(state[1].RD && !state[1].BANK[0]) begin
            fast_read<=cache_match;
            pair_read<=pair_now;
            fill_index<=col[7:0];
            fill_tag<={row_l,col[8]};
        end
    end

    always @(posedge clk) begin
        read_pins<=SDRAM_DQ;
        if(cache_match) dout<=ahead_hit ? ahead_data : word_q;
`ifdef SIM
        if(fast_read && captured && (captured_right ? dout[15:0] : dout[31:16])!==read_pins)
           $fatal(1,"SDRAM read buffer mismatch index=%h tag=%h",fill_index,fill_tag);
`endif
        captured<=state[4].RD;
        captured_right<=state[4].BANK[0];
        if(captured && !captured_right) dout[31:16]<=read_pins;
        if(captured && captured_right) dout[15:0]<=read_pins;
    end
    // At 2:1 CLK_MEM to CLK this covers the intervening CE_F.
    // Let PAUSE hold the consumer for the extra 25 MHz enable interval.
    assign read_busy=init_done && !fast_read && (state[1].RD || state[2].RD ||
                        state[3].RD || state[4].RD || state[5].RD);

    localparam CMD_NOP             = 3'b111;
	localparam CMD_ACTIVE          = 3'b011;
	localparam CMD_READ            = 3'b101;
	localparam CMD_WRITE           = 3'b100;
	localparam CMD_BURST_TERMINATE = 3'b110;
	localparam CMD_PRECHARGE       = 3'b010;
	localparam CMD_AUTO_REFRESH    = 3'b001;
	localparam CMD_LOAD_MODE       = 3'b000;
	
	// SDRAM state machines
	wire [22:1] a = ctrl_addr;
	wire [15:0] d = ctrl_data;
	wire  [1:0] dqm = ~ctrl_be;
    // Drive columns and banks directly from the slot number. On NOP
    // cycles these pins are ignored. During PRECHARGE, A10 is zero.
    // Keep tRRD and tRCD at two cycles or more. Slot 7 is a
    // right-side row open or a right-side write, never both.
    reg [12:0] phase_address;
    reg phase_bank;
    always @* begin
        phase_address=0;
        phase_bank=0;
        case(st_num_q[2:0])
            0: phase_address={3'b0,left_q[10:2],1'b0};
            1: begin phase_address={3'b0,right_q[10:2],1'b0}; phase_bank=1; end
            2: phase_address={2'b0,1'b0,left_q[10:2],1'b0};
            3: begin phase_address={3'b0,right_q[10:2],1'b0}; phase_bank=1; end
            5: phase_address={1'b0,left_q[22:11]};
            6: phase_address={3'b0,left_q[10:2],1'b0};
            7: begin
                phase_bank=1;
                phase_address=rcode_q==4'h8 ? {1'b0,right_q[22:11]} :
                                               {3'b0,right_q[10:2],1'b0};
            end
            default: ;
        endcase
        if(ahead_l || ahead_r) begin
            phase_address={3'b0,next_col,1'b0};
            phase_bank=ahead_r;
        end
        if(ctrl_we) phase_address[12:11]=dqm;
    end
	always @(posedge clk) begin
		SDRAM_DQ <= 'Z;
        {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS} <= {CMD_NOP,1'b1};
        if(!init_done_q || init) begin
            SDRAM_A<=0;
            SDRAM_BA<=0;
            if(!init) case(startup)
                8: begin
                    SDRAM_A<=13'h400;
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<={CMD_PRECHARGE,1'b0};
                end
                16,32: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<={CMD_AUTO_REFRESH,1'b0};
                48: begin
                    SDRAM_A<=MODE;
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<={CMD_LOAD_MODE,1'b0};
                end
                64: begin
                    SDRAM_BA<=2'b10;
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<={CMD_LOAD_MODE,1'b0};
                end
                default: ;
            endcase
        end else begin
            SDRAM_BA<={1'b0,phase_bank};
            SDRAM_A<=phase_address;
            if(ahead_l || ahead_r)
                {SDRAM_nRAS,SDRAM_nCAS,SDRAM_nWE,SDRAM_nCS}<={CMD_READ,1'b0};
            else case(ctrl_cmd)
                CTRL_RAS: begin
                    
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<=
                        ctrl_rfs ? {CMD_AUTO_REFRESH,1'b0} : {CMD_ACTIVE,1'b0};
                end
                CTRL_CAS: begin
                    
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<=
                        ctrl_we ? {CMD_WRITE,1'b0} : {CMD_READ,1'b0};
                    if(ctrl_we) SDRAM_DQ <= d;
                end
                CTRL_PRE: begin
                    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS}<={CMD_PRECHARGE,1'b0};
                end
                default: ;
            endcase
        end
    end

    assign SDRAM_CKE = 1;
	assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];
	
	
`ifdef DEBUG
	always @(posedge clk) begin
		reg [31: 0] div_cnt;
		reg [23: 0] num_cnt;
		
		if (ctrl_rfs) num_cnt <= num_cnt + 32'd1;
		
		div_cnt <= div_cnt + 1;
		if (div_cnt == 6400000) begin
			div_cnt <= '0;
			dbg_numrfs_in_64ms <= num_cnt;
			num_cnt <= '0;
		end
	end
	assign dbg_ctrl_bank = ctrl_bank;
	assign dbg_ctrl_cmd = ctrl_cmd;
	assign dbg_ctrl_we = ctrl_we;
	assign dbg_ctrl_rfs = ctrl_rfs;
	assign dbg_data_read = data_read0;
	assign dbg_out_read = out_read0;
	assign dbg_out_bank = out_bank;
`endif

	altddio_out
	#(
		.extend_oe_disable("OFF"),
		.intended_device_family("Cyclone V"),
		.invert_output("OFF"),
		.lpm_hint("UNUSED"),
		.lpm_type("altddio_out"),
		.oe_reg("UNREGISTERED"),
		.power_up_high("OFF"),
		.width(1)
	)
	sdramclk_ddr
	(
		.datain_h(1'b0),
		.datain_l(1'b1),
		.outclock(forward_clk),
		.dataout(SDRAM_CLK),
		.aclr(1'b0),
		.aset(1'b0),
		.oe(1'b1),
		.outclocken(1'b1),
		.sclr(1'b0),
		.sset(1'b0)
	);

endmodule
