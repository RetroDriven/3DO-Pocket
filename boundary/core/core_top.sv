//
// User core top-level
//
// Instantiated by the real top-level: apf_top
//

`default_nettype none

module core_top #(parameter integer SELECT_DELAY_BITS=22) (

//
// physical connections
//

///////////////////////////////////////////////////
// clock inputs 74.25mhz. not phase aligned, so treat these domains as asynchronous

input   wire            clk_74a, // mainclk1
input   wire            clk_74b, // mainclk1 

///////////////////////////////////////////////////
// cartridge interface
// switches between 3.3v and 5v mechanically
// output enable for multibit translators controlled by pic32

// GBA AD[15:8]
inout   wire    [7:0]   cart_tran_bank2,
output  wire            cart_tran_bank2_dir,

// GBA AD[7:0]
inout   wire    [7:0]   cart_tran_bank3,
output  wire            cart_tran_bank3_dir,

// GBA A[23:16]
inout   wire    [7:0]   cart_tran_bank1,
output  wire            cart_tran_bank1_dir,

// GBA [7] PHI#
// GBA [6] WR#
// GBA [5] RD#
// GBA [4] CS1#/CS#
//     [3:0] unwired
inout   wire    [7:4]   cart_tran_bank0,
output  wire            cart_tran_bank0_dir,

// GBA CS2#/RES#
inout   wire            cart_tran_pin30,
output  wire            cart_tran_pin30_dir,
// when GBC cart is inserted, this signal when low or weak will pull GBC /RES low with a special circuit
// the goal is that when unconfigured, the FPGA weak pullups won't interfere.
// thus, if GBC cart is inserted, FPGA must drive this high in order to let the level translators
// and general IO drive this pin.
output  wire            cart_pin30_pwroff_reset,

// GBA IRQ/DRQ
inout   wire            cart_tran_pin31,
output  wire            cart_tran_pin31_dir,

// infrared
input   wire            port_ir_rx,
output  wire            port_ir_tx,
output  wire            port_ir_rx_disable, 

// GBA link port
inout   wire            port_tran_si,
output  wire            port_tran_si_dir,
inout   wire            port_tran_so,
output  wire            port_tran_so_dir,
inout   wire            port_tran_sck,
output  wire            port_tran_sck_dir,
inout   wire            port_tran_sd,
output  wire            port_tran_sd_dir,
 
///////////////////////////////////////////////////
// cellular psram 0 and 1, two chips (64mbit x2 dual die per chip)

output  wire    [21:16] cram0_a,
inout   wire    [15:0]  cram0_dq,
input   wire            cram0_wait,
output  wire            cram0_clk,
output  wire            cram0_adv_n,
output  wire            cram0_cre,
output  wire            cram0_ce0_n,
output  wire            cram0_ce1_n,
output  wire            cram0_oe_n,
output  wire            cram0_we_n,
output  wire            cram0_ub_n,
output  wire            cram0_lb_n,

output  wire    [21:16] cram1_a,
inout   wire    [15:0]  cram1_dq,
input   wire            cram1_wait,
output  wire            cram1_clk,
output  wire            cram1_adv_n,
output  wire            cram1_cre,
output  wire            cram1_ce0_n,
output  wire            cram1_ce1_n,
output  wire            cram1_oe_n,
output  wire            cram1_we_n,
output  wire            cram1_ub_n,
output  wire            cram1_lb_n,

///////////////////////////////////////////////////
// sdram, 512mbit 16bit

output  wire    [12:0]  dram_a,
output  wire    [1:0]   dram_ba,
inout   wire    [15:0]  dram_dq,
output  wire    [1:0]   dram_dqm,
output  wire            dram_clk,
output  wire            dram_cke,
output  wire            dram_ras_n,
output  wire            dram_cas_n,
output  wire            dram_we_n,

///////////////////////////////////////////////////
// sram, 1mbit 16bit

output  wire    [16:0]  sram_a,
inout   wire    [15:0]  sram_dq,
output  wire            sram_oe_n,
output  wire            sram_we_n,
output  wire            sram_ub_n,
output  wire            sram_lb_n,

///////////////////////////////////////////////////
// vblank driven by dock for sync in a certain mode

input   wire            vblank,

///////////////////////////////////////////////////
// i/o to 6515D breakout usb uart

output  wire            dbg_tx,
input   wire            dbg_rx,

///////////////////////////////////////////////////
// i/o pads near jtag connector user can solder to

output  wire            user1,
input   wire            user2,

///////////////////////////////////////////////////
// RFU internal i2c bus 

inout   wire            aux_sda,
output  wire            aux_scl,

///////////////////////////////////////////////////
// RFU, do not use
output  wire            vpll_feed,


//
// logical connections
//

///////////////////////////////////////////////////
// video, audio output to scaler
output  wire    [23:0]  video_rgb,
output  wire            video_rgb_clock,
output  wire            video_rgb_clock_90,
output  wire            video_de,
output  wire            video_skip,
output  wire            video_vs,
output  wire            video_hs,
    
output  wire            audio_mclk,
input   wire            audio_adc,
output  wire            audio_dac,
output  wire            audio_lrck,

///////////////////////////////////////////////////
// bridge bus connection
// synchronous to clk_74a
output  wire            bridge_endian_little,
input   wire    [31:0]  bridge_addr,
input   wire            bridge_rd,
output  reg     [31:0]  bridge_rd_data,
input   wire            bridge_wr,
input   wire    [31:0]  bridge_wr_data,

///////////////////////////////////////////////////
// controller data
// 
// key bitmap:
//   [0]    dpad_up
//   [1]    dpad_down
//   [2]    dpad_left
//   [3]    dpad_right
//   [4]    face_a
//   [5]    face_b
//   [6]    face_x
//   [7]    face_y
//   [8]    trig_l1
//   [9]    trig_r1
//   [10]   trig_l2
//   [11]   trig_r2
//   [12]   trig_l3
//   [13]   trig_r3
//   [14]   face_select
//   [15]   face_start
//   [31:28] type
// joy values - unsigned
//   [ 7: 0] lstick_x
//   [15: 8] lstick_y
//   [23:16] rstick_x
//   [31:24] rstick_y
// trigger values - unsigned
//   [ 7: 0] ltrig
//   [15: 8] rtrig
//
input   wire    [31:0]  cont1_key,
input   wire    [31:0]  cont2_key,
input   wire    [31:0]  cont3_key,
input   wire    [31:0]  cont4_key,
input   wire    [31:0]  cont1_joy,
input   wire    [31:0]  cont2_joy,
input   wire    [31:0]  cont3_joy,
input   wire    [31:0]  cont4_joy,
input   wire    [15:0]  cont1_trig,
input   wire    [15:0]  cont2_trig,
input   wire    [15:0]  cont3_trig,
input   wire    [15:0]  cont4_trig
    
);

// not using the IR port, so turn off both the LED, and
// disable the receive circuit to save power
assign port_ir_tx = 0;
assign port_ir_rx_disable = 1;

// bridge endianness
assign bridge_endian_little = 0;

// cart is unused, so set all level translators accordingly
// directions are 0:IN, 1:OUT
assign cart_tran_bank3 = 8'hzz;
assign cart_tran_bank3_dir = 1'b0;
assign cart_tran_bank2 = 8'hzz;
assign cart_tran_bank2_dir = 1'b0;
assign cart_tran_bank1 = 8'hzz;
assign cart_tran_bank1_dir = 1'b0;
assign cart_tran_bank0 = 4'hf;
assign cart_tran_bank0_dir = 1'b1;
assign cart_tran_pin30 = 1'b0;      // reset or cs2, we let the hw control it by itself
assign cart_tran_pin30_dir = 1'bz;
assign cart_pin30_pwroff_reset = 1'b0;  // hardware can control this
assign cart_tran_pin31 = 1'bz;      // input
assign cart_tran_pin31_dir = 1'b0;  // input

// link port is unused, set to input only to be safe
// each bit may be bidirectional in some applications
assign port_tran_so = 1'bz;
assign port_tran_so_dir = 1'b0;     // SO is output only
assign port_tran_si = 1'bz;
assign port_tran_si_dir = 1'b0;     // SI is input only
assign port_tran_sck = 1'bz;
assign port_tran_sck_dir = 1'b0;    // clock direction can change
assign port_tran_sd = 1'bz;
assign port_tran_sd_dir = 1'b0;     // SD is input and not used

// tie off the rest of the pins we are not using


assign sram_a = 'h0;
assign sram_dq = {16{1'bZ}};
assign sram_oe_n  = 1;
assign sram_we_n  = 1;
assign sram_ub_n  = 1;
assign sram_lb_n  = 1;

assign dbg_tx = 1'bZ;
assign user1 = 1'bZ;
assign aux_scl = 1'bZ;
assign vpll_feed = 1'bZ;


wire [31:0] save_word;
wire save_ready,save_error,bios_loaded,bios_error;
wire ps_ready;
wire [31:0] cmd_bridge_rd_data, path_q;
wire [31:0] disc_status;
wire [31:0] monitor_reads, monitor_pc, monitor_cpu;
reg [18:0] monitor_lba=0;
reg [31:0] status_response=0;
// APF transmits the result of the previous read *before* stroking
// the next read. Hold its region and addressed save word together.
// Core Settings stores a two-bit display preference across launches.
reg [1:0] screen_setting=0, screen_response=0;
always @(posedge clk_74a) begin
    if(bridge_wr && bridge_addr==32'h33000000)screen_setting<=bridge_wr_data[1:0];
    if(bridge_rd && bridge_addr==32'h33000000)screen_response<=screen_setting;
end
reg [31:0] save_response=0;
reg [7:0] read_region=0;
always @(posedge clk_74a) if(bridge_rd) begin
    read_region<=bridge_addr[31:24];
    // Retain the addressed word until APF clocks out this response.
    case(bridge_addr)
        32'h36000000: status_response<=disc_status;
        32'h36000004: status_response<=monitor_reads;
        32'h36000008: status_response<={13'd0,monitor_lba};
        32'h3600000c: status_response<=monitor_pc;
        32'h36000010: status_response<=monitor_cpu;
        default: status_response<=0;
    endcase
    if(bridge_addr[31:15]==17'h04000) save_response<=save_word;
end
always @* begin
    case(read_region)
        8'h20: bridge_rd_data=save_response;
        8'h31: bridge_rd_data=path_q;
        8'h36: bridge_rd_data=status_response;
        8'h33: bridge_rd_data={30'd0,screen_response};
        8'hf8: bridge_rd_data=cmd_bridge_rd_data;
        default: bridge_rd_data=0;
    endcase
end

// host/target command handler
//
    wire            reset_n;                // driven by host commands, can be used as core-wide reset

    
// bridge host commands
// synchronous to clk_74a
    // Allow APF to finish setup on a missing ROM, so Quit still works.
    // host_go keeps the machine reset and boot_video blanks its output.
    reg [22:0] boot_limit=0;
    reg [19:0] setup_timeout=0;
    always @(posedge clk_74a) begin
        if(!boot_limit[22]) boot_limit<=boot_limit+1'b1;
        if(!dataslot_allcomplete) setup_timeout<=0;
        else if(!setup_timeout[19]) setup_timeout<=setup_timeout+1'b1;
    end
    wire status_boot_done = ps_ready || boot_limit[22]; 
    wire image_in_ram;
    synch_3 boot_sync(bios_loaded, image_in_ram, clk_74a);
    wire console_ready = ps_ready && image_in_ram && save_ready && !save_error && !bios_error;
    wire status_setup_done = dataslot_allcomplete && (console_ready || setup_timeout[19]); // rising edge triggers a target command
    wire            status_running = reset_n; // we are running as soon as reset_n goes high

    wire            dataslot_requestread;
    wire    [15:0]  dataslot_requestread_id;
    wire            dataslot_requestread_ack = 1;
    wire            dataslot_requestread_ok = save_ready && !save_error;

    wire            dataslot_requestwrite;
    wire    [15:0]  dataslot_requestwrite_id;
    wire    [31:0]  dataslot_requestwrite_size;
    wire            dataslot_requestwrite_ack = dataslot_requestwrite;
    wire            dataslot_requestwrite_ok =
        dataslot_requestwrite_id==5 ? (dataslot_requestwrite_size==131072) :
        dataslot_requestwrite_id==1 ? (dataslot_requestwrite_size==1048576) :
        dataslot_requestwrite_id==2 ? (dataslot_requestwrite_size==32768 || dataslot_requestwrite_size==0) :
        // The deferred slots can be revisited by a host restart.
        // 0082 is a readiness check, never a request to replace slot 0
        // or rearm NVRAM. A reply of 2 here would never become ready.
        (dataslot_requestwrite_id==0 || dataslot_requestwrite_id==3 || dataslot_requestwrite_id==4);

    wire            dataslot_update;
    wire    [15:0]  dataslot_update_id;
    wire    [31:0]  dataslot_update_size;
    
    wire            dataslot_allcomplete;

    wire     [31:0] rtc_epoch_seconds;
    wire     [31:0] rtc_date_bcd;
    wire     [31:0] rtc_time_bcd;
    wire            rtc_valid;

    wire            savestate_supported = 1'd0;
    wire    [31:0]  savestate_addr = 32'd0;
    wire    [31:0]  savestate_size = 32'd0;
    wire    [31:0]  savestate_maxloadsize = 32'd0;

    wire            savestate_start;
    wire            savestate_start_ack = 1'd0;
    wire            savestate_start_busy = 1'd0;
    wire            savestate_start_ok = 1'd0;
    wire            savestate_start_err = 1'd0;

    wire            savestate_load;
    wire            savestate_load_ack = 1'd0;
    wire            savestate_load_busy = 1'd0;
    wire            savestate_load_ok = 1'd0;
    wire            savestate_load_err = 1'd0;
    
    wire            osnotify_inmenu;

// bridge target commands
// synchronous to clk_74a

    wire             target_dataslot_read;       
    wire             target_dataslot_write = 1'd0;
    wire             target_dataslot_getfile;
    wire             target_dataslot_openfile;
    
    wire [3:0]      target_trace;
    wire            target_dataslot_ack;        
    wire            target_dataslot_done;
    wire    [2:0]   target_dataslot_err;

    wire     [15:0]  target_dataslot_id;
    wire     [31:0]  target_dataslot_slotoffset;
    wire     [31:0]  target_dataslot_bridgeaddr;
    wire     [31:0]  target_dataslot_length;
    
    wire    [31:0]  target_buffer_param_struct = 32'h31000000;
    wire    [31:0]  target_buffer_resp_struct = 32'h31000000;
    
// bridge data slot access
// synchronous to clk_74a

    wire    [9:0]   datatable_addr;
    wire            datatable_wren;
    wire    [31:0]  datatable_data;
    wire    [31:0]  datatable_q;

core_bridge_cmd icb (

    .clk                ( clk_74a ),
    .reset_n            ( reset_n ),

    .bridge_endian_little   ( bridge_endian_little ),
    .bridge_addr            ( bridge_addr ),
    .bridge_rd              ( bridge_rd ),
    .bridge_rd_data         ( cmd_bridge_rd_data ),
    .bridge_wr              ( bridge_wr ),
    .bridge_wr_data         ( bridge_wr_data ),
    
    .status_boot_done       ( status_boot_done ),
    .status_setup_done      ( status_setup_done ),
    .status_running         ( status_running ),

    .dataslot_requestread       ( dataslot_requestread ),
    .dataslot_requestread_id    ( dataslot_requestread_id ),
    .dataslot_requestread_ack   ( dataslot_requestread_ack ),
    .dataslot_requestread_ok    ( dataslot_requestread_ok ),

    .dataslot_requestwrite      ( dataslot_requestwrite ),
    .dataslot_requestwrite_id   ( dataslot_requestwrite_id ),
    .dataslot_requestwrite_size ( dataslot_requestwrite_size ),
    .dataslot_requestwrite_ack  ( dataslot_requestwrite_ack ),
    .dataslot_requestwrite_ok   ( dataslot_requestwrite_ok ),

    .dataslot_update            ( dataslot_update ),
    .dataslot_update_id         ( dataslot_update_id ),
    .dataslot_update_size       ( dataslot_update_size ),
    
    .dataslot_allcomplete   ( dataslot_allcomplete ),

    .rtc_epoch_seconds      ( rtc_epoch_seconds ),
    .rtc_date_bcd           ( rtc_date_bcd ),
    .rtc_time_bcd           ( rtc_time_bcd ),
    .rtc_valid              ( rtc_valid ),
    
    .savestate_supported    ( savestate_supported ),
    .savestate_addr         ( savestate_addr ),
    .savestate_size         ( savestate_size ),
    .savestate_maxloadsize  ( savestate_maxloadsize ),

    .savestate_start        ( savestate_start ),
    .savestate_start_ack    ( savestate_start_ack ),
    .savestate_start_busy   ( savestate_start_busy ),
    .savestate_start_ok     ( savestate_start_ok ),
    .savestate_start_err    ( savestate_start_err ),

    .savestate_load         ( savestate_load ),
    .savestate_load_ack     ( savestate_load_ack ),
    .savestate_load_busy    ( savestate_load_busy ),
    .savestate_load_ok      ( savestate_load_ok ),
    .savestate_load_err     ( savestate_load_err ),

    .osnotify_inmenu        ( osnotify_inmenu ),
    
    .target_dataslot_read       ( target_dataslot_read ),
    .target_dataslot_write      ( target_dataslot_write ),
    .target_dataslot_getfile    ( target_dataslot_getfile ),
    .target_dataslot_openfile   ( target_dataslot_openfile ),
    
    .target_trace               ( target_trace ),
    .target_dataslot_ack        ( target_dataslot_ack ),
    .target_dataslot_done       ( target_dataslot_done ),
    .target_dataslot_err        ( target_dataslot_err ),

    .target_dataslot_id         ( target_dataslot_id ),
    .target_dataslot_slotoffset ( target_dataslot_slotoffset ),
    .target_dataslot_bridgeaddr ( target_dataslot_bridgeaddr ),
    .target_dataslot_length     ( target_dataslot_length ),

    .target_buffer_param_struct ( target_buffer_param_struct ),
    .target_buffer_resp_struct  ( target_buffer_resp_struct ),
    
    .datatable_addr         ( datatable_addr ),
    .datatable_wren         ( datatable_wren ),
    .datatable_data         ( datatable_data ),
    .datatable_q            ( datatable_q )

);



////////////////////////////////////////////////////////////////////////////////////////




// Both PSRAM controllers must be ready for BIOS download before APF
// releases the console. They remain configured through console resets.
wire CLK, CLK_MEM, CLK_DRAM, VCLK, VCLK90, sys_lock, vid_lock;
wire pll_core_locked_s;
synch_3 lock_sync(sys_lock & vid_lock, pll_core_locked_s, clk_74a);
altera_pll #(
    .fractional_vco_multiplier("true"), .reference_clock_frequency("74.25 MHz"),
    .operation_mode("normal"), .number_of_clocks(3),
    .output_clock_frequency0("50.000000 MHz"), .phase_shift0("0 ps"), .duty_cycle0(50),
    .output_clock_frequency1("100.000000 MHz"), .phase_shift1("0 ps"), .duty_cycle1(50),
    // Only the forwarded main RAM pin is delayed. Commands and
    // capture registers stay on the original memory clock.
    .output_clock_frequency2("100.000000 MHz"), .phase_shift2("1250 ps"), .duty_cycle2(50),
    .pll_type("General"), .pll_subtype("General")
) sys_pll (.refclk(clk_74a), .rst(1'b0), .fbclk(1'b0), .fboutclk(),
           .locked(sys_lock), .outclk({CLK_DRAM,CLK_MEM,CLK}));
altera_pll #(
    .fractional_vco_multiplier("true"), .reference_clock_frequency("74.25 MHz"),
    .operation_mode("normal"), .number_of_clocks(2),
    .output_clock_frequency0("49.090800 MHz"), .phase_shift0("0 ps"), .duty_cycle0(50),
    .output_clock_frequency1("49.090800 MHz"), .phase_shift1("5093 ps"), .duty_cycle1(50),
    .pll_type("General"), .pll_subtype("General")
) vid_pll (.refclk(clk_74b), .rst(1'b0), .fbclk(1'b0), .fboutclk(),
           .locked(vid_lock), .outclk({VCLK90,VCLK}));

wire RST_N, request_run, dram_ready, dram_read_busy;
synch_3 run_sync(pll_core_locked_s, request_run, CLK);
// Minimum 327 us at 50 MHz with the PSRAM deselected after lock.
reg [14:0] power_timer = 0;
always @(posedge CLK) begin
    if (!request_run) power_timer <= 0;
    else if (!power_timer[14]) power_timer <= power_timer + 1'b1;
end
wire chips_up_l, chips_up_r;
wire run_vram = power_timer[14];
wire memory_ready = chips_up_l && chips_up_r && run_vram;
synch_3 ready_sync(memory_ready, ps_ready, clk_74a);
wire host_go;
// Data slot bit 7 restarts the host session without replacing the FPGA.
 // Hold outgoing NVRAM intact for 0080. Only a new validated slot-2
 // write may rearm import. ROM is immutable once completely loaded.
wire restart_slots;
wire rearm_save = !reset_n && dataslot_requestwrite && dataslot_requestwrite_ok &&
                  dataslot_requestwrite_id==2 && save_ready;
// One-shot APF menu command. The bridge reads zero at 0x34000000.
// Reset only the console. PSRAM, BIOS and save RAM stay configured.
reg bios_only=0;
reg [13:0] bios_hold=0;
wire watchdog_out, watchdog_sync_q;
synch_3 watchdog_sync(watchdog_out, watchdog_sync_q, clk_74a);
wire reset_to_bios=bridge_wr && bridge_addr==32'h34000000 &&
                   bridge_wr_data==32'd1 && reset_n && status_setup_done;
// Reset Game keeps the current media parser and loaded BIN/ISO open.
wire reset_game=bridge_wr && bridge_addr==32'h35000000 &&
                bridge_wr_data==32'd1 && reset_n && status_setup_done;
reg mount_start=0;
wire media_ready;
wire [31:0] media_bytes;
reg medium_ready=0;
wire sector_read;
// Deferred slot reloads use host command 008A. Always probe again, even
// for the same size. Early slot notifications before first boot only
// populate disc_bytes. No additional Ready to Run handshake is required.
reg selected_again=0;
// Retry a failed first probe too. Full FPGA reload clears selected_again,
 // so a cold retry must keep using slot 0 instead of forcing a reopen.
// A good mount keeps its original CUE offsets and open companion.
wire retry_empty=reset_game && (selected_again || disc_bytes!=0) &&
                 media_ready && media_bytes==0;
wire reload_game=reset_n && mount_start &&
                 ((dataslot_update && dataslot_update_id==0) || retry_empty);
// After a game change the host can still be closing the picker, updating
// slot 0 or finishing an old request. Keep the target port idle for
// 2^22 bridge clocks (~56 ms) after reset exit AND menu close.
reg [1:0] drain=0;
// A full bitstream reload loses all outgoing menu history. Even a
// nominally fresh launch must wait for the host to regain focus.
// 2^25 clocks at 74.25 MHz = 452 ms. Test benches reduce both delays.
localparam integer PROBE_DELAY_BITS=SELECT_DELAY_BITS>=22 ? 25 : SELECT_DELAY_BITS;
reg [PROBE_DELAY_BITS-1:0] select_delay='1;
// Deferred picker 4 is independent of save-owning game 0. Only a
// completed 008A selection ejects the drive. Cancel and startup slot
// enumeration do nothing. Force a new TOC even for equal-size images.
wire change_disc=reset_n && status_setup_done && medium_ready &&
                 dataslot_update && dataslot_update_id==4;
reg swapping=0, swap_source=0;
wire changing_slot=restart_slots || reload_game || change_disc;
always @(posedge clk_74a) begin
    if(!ps_ready || restart_slots || (reload_game && !retry_empty)) begin
        swapping<=0;
        swap_source<=0;
    end else if(change_disc) begin
        swapping<=1;
    end else if(swapping) begin
        // Bind the new source only after the old sector has drained.
        if(!mount_start) swap_source<=1;
        if(!remount && mount_start && media_ready) swapping<=0;
    end
end
always @(posedge clk_74a) begin
    if(!ps_ready)selected_again<=0;
    else if(restart_slots || change_disc || (reload_game && dataslot_update && dataslot_update_id==0))
        selected_again<=1;
    if(!ps_ready || changing_slot || (!mount_start && (!reset_n || osnotify_inmenu)))
        select_delay<='1;
    else if(select_delay!=0 && reset_n && status_setup_done && console_ready &&
            !osnotify_inmenu && drain==0 && !mount_start)
        select_delay<=select_delay-1'b1;
end
reg remount=0;
reg [5:0] settle=0;
// An old sector request takes several clocks to reach the APF queue.
// DONE stays high until dispatch. Wait for a fresh low then a high
// before reusing the target command port for the new header or CUE.
always @(posedge clk_74a) begin
    if(!ps_ready) drain<=0;
    else if(sector_read) drain<=1;
    else if(drain==1 && !target_dataslot_done) drain<=2;
    else if(drain==2 && target_dataslot_done) drain<=0;
end
always @(posedge clk_74a) begin
    if(restart_slots) begin
        bios_only<=0; bios_hold<=0;
    end else if(reset_to_bios || reset_game || reload_game) begin
        bios_only<=reset_to_bios;
        bios_hold<=14'd8192;
    end else if(change_disc) begin
        bios_only<=0;
    end else if(watchdog_sync_q) begin
        // The BIOS can request a hardware restart during media checks.
        // Resetting CLIO clears the pin. Keep APF, the mount and NVRAM live.
        bios_hold<=14'd8192;
    end else if(bios_hold!=0 && !osnotify_inmenu && (bios_hold!=1 || drain==0))
        bios_hold<=bios_hold-1'b1;
    if(!ps_ready || restart_slots) begin
        mount_start<=0;
        remount<=0;
        settle<=0;
    end else if(reload_game || change_disc) begin
        remount<=1;
        settle<=63;
    end else if(remount) begin
        // Allow drive eject or console reset to cross to the CD clock.
        if(settle!=0) settle<=settle-1'b1;
        else if(mount_start) begin
            if(media_ready && drain==0) mount_start<=0;
        end else if(!media_ready && !osnotify_inmenu) begin
            // The old geometry and parser state are now discarded.
            remount<=0;
        end
    end else if(reset_n && status_setup_done && console_ready && !osnotify_inmenu &&
                select_delay==0 && drain==0) mount_start<=1;
end
// Register the release qualification in the bridge domain. The reset
// hold also keeps the animation from playing behind the system menu.
always @(posedge clk_74a)
    medium_ready<=!reset_to_bios && !reset_game && !reload_game && bios_hold==0 &&
                  ((swapping && medium_ready) || (!remount && (media_ready || bios_only)));
// Always accept APF Ready to Run before issuing the first target command.
// Keep the ARM in reset only until the disc is ready or the probe fails.
synch_3 release_sync(reset_n && status_setup_done && console_ready && medium_ready, host_go, CLK);
synch_3 init_sync(host_go && dram_ready && bios_loaded && memory_ready, RST_N, CLK);

// The slot table stores two 32-bit entries per slot, ID then length.
// Before boot sample the deferred disc length. Once all slots have
// arrived report a full 32 KiB save to the APF shutdown reader.
reg [31:0] disc_bytes=0;
reg updated=0, table_written=0;
reg [2:0] complete_delay=0;
always @(posedge clk_74a) begin
    complete_delay<={complete_delay[1:0],dataslot_allcomplete};
    if(restart_slots) begin
        updated<=0;
        disc_bytes<=0;
        table_written<=0;
        complete_delay<=0;
    end
    // APF may write slot 0 after 008F or deliver a table update without
    // 008A. Capture a late size before the probe. Ignore OPEN_BIN updates
    // while mounted and never substitute the nonvolatile slot's length.
    if(!updated && !dataslot_allcomplete && !restart_slots) disc_bytes<=datatable_q;
    if(bridge_wr && bridge_addr==32'hf8002004 && (!mount_start || remount) &&
       (dataslot_allcomplete || restart_slots)) begin
        disc_bytes<=bridge_wr_data;
        updated<=1;
    end
    if ((dataslot_update && dataslot_update_id==0) || change_disc) begin
        disc_bytes<=dataslot_update_size;
        updated<=1;
    end
    if(datatable_wren && !restart_slots) table_written<=1;
    if(!ps_ready) begin
        table_written<=0;
        updated<=0;
        disc_bytes<=0;
        complete_delay<=0;
    end
end
assign datatable_wren=complete_delay[2] && !table_written;
assign datatable_addr=datatable_wren ? 10'd5 : 10'd1;
assign datatable_data=32'd32768;
// The bridge may finish a pending sector, but a restarted drive sees
// zero blocks and cannot mount the old image or send data to the CPU.
assign restart_slots = !reset_n && mount_start &&
                       (dataslot_requestread || dataslot_requestwrite ||
                        (dataslot_update && dataslot_update_id==0));
wire [31:0] sector_offset;
wire stream_slot;
wire [3:0] mount_step;
wire [3:0] mount_error;
assign target_dataslot_id=stream_slot ? 16'd3 : swap_source ? 16'd4 : 16'd0;
// Menu readback stays in the bridge domain. Keep the first sector
// error until the next mount. No video overlay or button shortcut.
reg [2:0] sector_error=0;
reg saw_sector=0;
always @(posedge clk_74a)begin
    if(!mount_start)begin saw_sector<=0;sector_error<=0;end
    else begin
        if(sector_read)saw_sector<=1;
        if(drain==2 && target_dataslot_done && sector_error==0)
            sector_error<=target_dataslot_err;
    end
end
assign disc_status={mount_step,(saw_sector ? {1'b0,sector_error} : mount_error),
                    selected_again,stream_slot,bios_only,saw_sector,
                    (media_bytes!=0 ? {target_trace[3],media_bytes[29:11]} :
                     (mount_error==8 || mount_error==9) ? {target_trace,disc_bytes[15:0]} :
                     disc_bytes[19:0])};
wire [31:0] cooked_bytes=(bios_only || swapping) ? 32'd0 : media_bytes;
media_mount #(.RETRY_BITS(SELECT_DELAY_BITS)) media(
    .bridge_clk(clk_74a),.enable(mount_start),.mounted(media_ready),.allow_reopen(selected_again),
    .disc_bytes(disc_bytes),.datatable_q(datatable_q),
    .bridge_addr(bridge_addr),.bridge_wr_data(bridge_wr_data),.bridge_rd(bridge_rd),.bridge_wr(bridge_wr),
    .path_q(path_q),.cooked_bytes(media_bytes),
    .stream_slot(stream_slot),.mount_step(mount_step),.mount_error(mount_error),
    .sector_read(sector_read),.sector_offset(sector_offset),
    .target_dataslot_read(target_dataslot_read),.target_dataslot_getfile(target_dataslot_getfile),
    .target_dataslot_openfile(target_dataslot_openfile),.target_dataslot_slotoffset(target_dataslot_slotoffset),
    .target_dataslot_bridgeaddr(target_dataslot_bridgeaddr),.target_dataslot_length(target_dataslot_length),
    .target_dataslot_ack(target_dataslot_ack),.target_dataslot_done(target_dataslot_done),.target_dataslot_err(target_dataslot_err)
);
// Tune the resident pages for measured disc sizes, regardless of
// ISO or raw sector storage. A collision only changes performance.
// Freeze the map before the CPU starts. Never migrate a live display.
reg [3:0] layout_pick=15, layout_active=15;
always @(posedge CLK) begin
    if(!RST_N) begin
        case(cooked_bytes[29:11])
            19'd56702:  layout_pick<=0;  // Wolfenstein demo
            19'd327980: layout_pick<=1;  // Road & Track
            19'd63017:  layout_pick<=2;  // REAL DOOM
            19'd197420: layout_pick<=3;  // Gex
            19'd61264:  layout_pick<=4;  // MK2 V12, two fighting buffers
            default:    layout_pick<=15;
        endcase
        layout_active<=layout_pick;
    end
end
wire [31:0] PDI, rom_q;
wire [7:0] save_byte_q;
wire [1:0] bios_req, bios_done;
wire [17:0] bios_addr;
wire [31:0] bios_data, bios_q;
wire bios_write,rom_wait;
wire [31:0] disc_req;
wire [15:0] cd_data;
wire cd_wr,cd_data_en,cd_info_en,disc_req_en,disc_reset_n,disc_error,disc_present;
wire audio_strobe;
wire [31:0] vram_read;
wire [63:0] block_read;
wire block_lvalid, block_rvalid, block_rfill;
wire wait_l, wait_r, busy_l, busy_r, early_l, early_r;
reg [12:0] pad_keys=0, pad_meta=0, pad_sync=0, suppressed=0;
reg [1:0] menu_pad=0;
// Keep inputs used by the OS out of the serial pad packet.
// Suppress a held key until release so closing a menu cannot skip video.
wire [12:0] reserve_keys = (!RST_N || menu_pad[1]) ? 13'h1fff : 13'd0;
always @(posedge CLK) begin
    menu_pad<={menu_pad[0],osnotify_inmenu};
    pad_meta<={2'b00,cont1_key[8],cont1_key[9],cont1_key[14],cont1_key[15],
               cont1_key[6],cont1_key[5],cont1_key[4],cont1_key[0],
               cont1_key[1],cont1_key[2],cont1_key[3]};
    pad_sync<=pad_meta;
    suppressed<=(suppressed | reserve_keys) & pad_sync;
    pad_keys<=pad_sync & ~(suppressed | reserve_keys);
end
wire [23:2] LA, RA;
wire LRAS0_N, LRAS2_N, LRAS3_N, RRAS0_N, RRAS2_N, RRAS3_N;
wire [3:0] LCODE, RCODE;
wire [1:0] LWE_N, RWE_N, ext_lwe, ext_rwe;
wire [31:0] mem_write, dram_read;
wire ext_lrd, ext_rrd, MCLK_CE;
wire [17:0] block_la, block_ra;
wire [63:0] block_write;
wire block_lwr, block_rwr, block_lrd, block_rrd, block_fill;
wire [19:0] PA;
wire [7:0] PDO;
wire ROM_SEL, ROMCS_N, SRAMW_N, SRAMR_N, PBDIN, PBDOUT, PBCLK;
wire [23:0] RGB;
wire HS_N, VS_N, HBLK_N, VBLK_N, DCLK, FIELD;
wire [15:0] AUDIOL, AUDIOR;

wire [18:0] dbg_received,dbg_committed;
wire [31:0] dbg_file;
wire [1:0] dbg_fault;
wire [31:0] dbg_pc,dbg_prev,dbg_addr,dbg_first,dbg_ir,dbg_steps;
wire [7:0] dbg_flags,dbg_state;
wire post_valid;
wire [31:0] post_cause,post_addr,post_want,post_got,post_code;
wire vram_wait=early_l || early_r || wait_l || wait_r || busy_l || busy_r;
// Seal the ROM after initial setup, including across warm APF reloads.
reg boot_sealed=0;
always @(posedge clk_74a) begin
    if(!ps_ready) boot_sealed<=0;
    else if(dataslot_allcomplete && image_in_ram) boot_sealed<=1;
end
pocket_bios bootrom (
    .dbg_received(dbg_received),.dbg_committed(dbg_committed),
    .dbg_file(dbg_file),.dbg_fault(dbg_fault),
    .power_ok(ps_ready), .bridge_clk(clk_74a), .bridge_wr(bridge_wr && !boot_sealed), .bridge_addr(bridge_addr),
    .bridge_wr_data(bridge_wr_data), .clk(CLK), .mem_clk(CLK_MEM),
    .mem_ready(memory_ready), .run(RST_N), .rom_cs(!ROMCS_N), .kanji(ROM_SEL),
    .pa(PA), .image_error(bios_error), .loaded(bios_loaded), .rom_wait(rom_wait),
    .rom_q(rom_q), .req(bios_req), .write_op(bios_write), .addr(bios_addr),
    .data(bios_data), .done(bios_done), .read_data(bios_q)
);
pocket_save nvram (
    .power_ok(ps_ready && !rearm_save), .bridge_clk(clk_74a), .bridge_wr(bridge_wr), .start(complete_delay[2]),
    .bridge_addr(bridge_addr), .bridge_wr_data(bridge_wr_data), .host_q(save_word),
    .ready(save_ready), .error(save_error), .clk(CLK), .run(RST_N),
    .mclk_ce(1'b1), .cpu_write(!SRAMW_N), .pa(PA), .pdo(PDO), .cpu_q(save_byte_q)
);
assign PDI = !SRAMR_N ? {24'b0,save_byte_q} : rom_q;
pocket_disc drive(.clk(CLK),.reset_n(RST_N),.bridge_clk(clk_74a),
    .disc_bytes(cooked_bytes),.target_dataslot_read(sector_read),
    .target_dataslot_id(),.target_dataslot_slotoffset(sector_offset),.target_dataslot_bridgeaddr(),.target_dataslot_length(),.*);
// Observe the logical 2048-byte sector before CUE conversion to raw offsets.
// The host's header probes are separate from requests by the emulated drive.
always @(posedge clk_74a) begin
    if(!mount_start || swapping || bios_only || !reset_n || bios_hold!=0) monitor_lba<=0;
    else if(sector_read) monitor_lba<=sector_offset[29:11];
end
pocket_disc_monitor monitor(
    .clk(CLK),.bridge_clk(clk_74a),.run(RST_N),.present(disc_present),
    .drive_reset_n(disc_reset_n),.read_error(disc_error),
    .payload(cd_wr && cd_data_en),.arm_reset(dbg_flags[6]),
    .pc(dbg_pc),.steps(dbg_steps[23:0]),
    .reads_q(monitor_reads),.pc_q(monitor_pc),.cpu_q(monitor_cpu));

// External row reads stream to the serial shift registers. Let
// MADAM launch CLUT and video DMA on schedule while these drain.
// A new RAS on an occupied lane must wait for the VRAM ready logic.
// Scalar reads and writes, copies, fills and SDRAM reads still stall.
wire ras_l, ras_r, block_store_l, block_store_r;
wire conflict_l = block_lrd && !LRAS0_N && !ras_l;
wire conflict_r = block_rrd && !RRAS0_N && !ras_r;
wire row_hold = block_store_l || block_store_r || conflict_l || conflict_r;
Compact machine (
    .PAL(1'b0), .dsp_stall_mode(1'b0), .disable_hinterp(1'b0),
    // Keep the legacy map parameter for stock-memory control simulations.
    // This keeps the boot display list and palette in the fast window.
    .disable_vinterp(1'b0), .BRAM1_OFFS(layout_active),
    .mem_wait(early_l || early_r || wait_l || wait_r || row_hold || dram_read_busy), .*
);

wire rd_l;
wire [1:0] wr_l;
wire [17:0] addr_l;
wire [15:0] data_l;
lane_request request_l (
    .clk(CLK), .reset_n(RST_N), .ras(!LRAS0_N),
    .rd(ext_lrd), .wr(ext_lwe), .addr(LA[19:2]),
    .data_in(mem_write[31:16]), .stall_now(early_l),
    .ras_q(ras_l), .rd_q(rd_l), .wr_q(wr_l), .addr_q(addr_l), .data_q(data_l)
);
pocket_vram_lane lane_l (
    .bios_req(bios_req[1]), .bios_write(bios_write), .bios_addr(bios_addr),
    .bios_data(bios_data[31:16]), .bios_q(bios_q[31:16]), .bios_done(bios_done[1]),
    .clk(CLK_MEM), .reset_n(run_vram), .initialized(chips_up_l), .ras(ras_l),
    .rd(rd_l), .wr(wr_l), .addr(addr_l),
    .wdata(data_l), .rdata(vram_read[31:16]),
    .wait_cpu(wait_l), .block_rd(block_lrd), .block_wr(block_lwr),
    .block_fill(block_fill), .block_addr(block_la),
    .block_data({block_write[63:48],block_write[31:16]}),
    .block_q({block_read[63:48],block_read[31:16]}),
    .block_ack(block_lvalid), .block_busy(busy_l), .block_store(block_store_l),
    .ram_a(cram0_a), .ram_dq(cram0_dq), .ram_clk(cram0_clk), .ram_cre(cram0_cre),
    .ram_ce0_n(cram0_ce0_n), .ram_ce1_n(cram0_ce1_n), .ram_adv_n(cram0_adv_n),
    .ram_oe_n(cram0_oe_n), .ram_we_n(cram0_we_n),
    .ram_ub_n(cram0_ub_n), .ram_lb_n(cram0_lb_n)
);

wire rd_r;
wire [1:0] wr_r;
wire [17:0] addr_r;
wire [15:0] data_r;
lane_request request_r (
    .clk(CLK), .reset_n(RST_N), .ras(!RRAS0_N),
    .rd(ext_rrd), .wr(ext_rwe), .addr(RA[19:2]),
    .data_in(mem_write[15:0]), .stall_now(early_r),
    .ras_q(ras_r), .rd_q(rd_r), .wr_q(wr_r), .addr_q(addr_r), .data_q(data_r)
);
pocket_vram_lane lane_r (
    .bios_req(bios_req[0]), .bios_write(bios_write), .bios_addr(bios_addr),
    .bios_data(bios_data[15:0]), .bios_q(bios_q[15:0]), .bios_done(bios_done[0]),
    .clk(CLK_MEM), .reset_n(run_vram), .initialized(chips_up_r), .ras(ras_r),
    .rd(rd_r), .wr(wr_r), .addr(addr_r),
    .wdata(data_r), .rdata(vram_read[15:0]),
    .wait_cpu(wait_r), .block_rd(block_rrd), .block_wr(block_rwr),
    .block_fill(block_rfill), .block_addr(block_ra),
    .block_data({block_write[47:32],block_write[15:0]}),
    .block_q({block_read[47:32],block_read[15:0]}),
    .block_ack(block_rvalid), .block_busy(busy_r), .block_store(block_store_r),
    .ram_a(cram1_a), .ram_dq(cram1_dq), .ram_clk(cram1_clk), .ram_cre(cram1_cre),
    .ram_ce0_n(cram1_ce0_n), .ram_ce1_n(cram1_ce1_n), .ram_adv_n(cram1_adv_n),
    .ram_oe_n(cram1_oe_n), .ram_we_n(cram1_we_n),
    .ram_ub_n(cram1_ub_n), .ram_lb_n(cram1_lb_n)
);
// Include the upstream 2 MiB main-RAM controller and its physical I/O.
// Board electrical timing and mobile SDRAM initialization remain unverified.
sdram main_ram (
    .SDRAM_CLK(dram_clk), .SDRAM_A(dram_a), .SDRAM_BA(dram_ba), .SDRAM_DQ(dram_dq),
    .SDRAM_DQML(dram_dqm[0]), .SDRAM_DQMH(dram_dqm[1]), .SDRAM_nCS(),
    .SDRAM_nWE(dram_we_n), .SDRAM_nRAS(dram_ras_n), .SDRAM_nCAS(dram_cas_n),
    .SDRAM_CKE(dram_cke), .clk(CLK_MEM), .forward_clk(CLK_DRAM), .init(~host_go), .sync(MCLK_CE),
    .ready(dram_ready), .read_busy(dram_read_busy),
    .laddr({2'b00,~LRAS3_N,LA[19:2]}), .lwe(~LWE_N), .lras({!LRAS3_N,!LRAS2_N}), .lcode(LCODE),
    .raddr({2'b00,~RRAS3_N,RA[19:2]}), .rwe(~RWE_N), .rras({!RRAS3_N,!RRAS2_N}), .rcode(RCODE),
    .din(mem_write), .dout(dram_read), .rfs(!LRAS0_N || !RRAS0_N)
);
reg pad_ce;
always @(posedge CLK) pad_ce <= ~pad_ce;
HPS2PAD pad (
    .CLK(CLK), .RST(!RST_N), .CE(pad_ce), .PBDIN(PBDIN), .PBDOUT(PBDOUT), .PBCLK(PBCLK),
    .EXPBDIN(1'b1), .EXPBDOUT(), .PAD_SEL(3'd1), .ARCADE_SEL(2'b0), .STICK_EN(1'b0),
    .MOUSE_EN(1'b0), .ARCADE_SERVICE(1'b0), .joystick_0(pad_keys),
    .joystick_1(13'b0), .joystick_2(13'b0), .joystick_3(13'b0),
    .joy0_x0(8'b0), .joy0_y0(8'b0), .joy0_x1(8'b0), .joy0_y1(8'b0),
    .joy1_x0(8'b0), .joy1_y0(8'b0), .joy1_x1(8'b0), .joy1_y1(8'b0), .ps2_mouse(25'b0)
);
assign video_rgb_clock = VCLK;
assign video_rgb_clock_90 = VCLK90;
wire [23:0] raw_rgb;
wire raw_hs,raw_vs,raw_de,raw_skip;
boot_video display(
    .vclk(VCLK), .run(RST_N), .hs_n(HS_N), .vs_n(VS_N),
    .hblk_n(HBLK_N), .vblk_n(VBLK_N), .dclk(DCLK), .rgb(RGB),
    .pixels(raw_rgb), .de(raw_de), .skip(raw_skip), .vs(raw_vs), .hs(raw_hs));
screen_mode scaler(
    .vclk(VCLK),.requested(screen_setting),.native_video(1'b1),
    .in_rgb(raw_rgb),.in_vs(raw_vs),.in_hs(raw_hs),.in_de(raw_de),.in_skip(raw_skip),
    .video_rgb(video_rgb),.video_vs(video_vs),.video_hs(video_hs),.video_de(video_de),.video_skip(video_skip)
);
pocket_audio audio(.clk_sys(CLK), .clk_74a(clk_74a), .run(RST_N),
    .audio_strobe(audio_strobe), .left(AUDIOL), .right(AUDIOR),
    .audio_mclk(audio_mclk), .audio_dac(audio_dac), .audio_lrck(audio_lrck));
endmodule

// Passive only. No outputs are used by the machine, reset logic or drive.
// Count complete 1024-word sectors on the CD side, never APF probes, partial
// transfers or TOC words. An ARM soft reset retains the current disc history.
module pocket_disc_monitor(
    input wire clk,bridge_clk,run,present,drive_reset_n,read_error,payload,arm_reset,
    input wire [31:0] pc,
    input wire [23:0] steps,
    output reg [31:0] reads_q=0,pc_q=0,cpu_q=0
);
    reg [9:0] words=0;
    reg [23:0] sectors=0;
    reg [7:0] resets=0;
    reg fault=0,reset_old=0;
    always @(posedge clk) begin
        reset_old<=arm_reset;
        if(!run || !present) begin
            words<=0;
            sectors<=0;
            resets<=0;
            fault<=0;
        end else begin
            if(arm_reset && !reset_old && !(&resets)) resets<=resets+1'b1;
            if(read_error) fault<=1;
            if(!drive_reset_n || read_error || !payload) words<=0;
            else begin
                words<=words+1'b1;
                if(&words) sectors<=sectors+1'b1;
            end
        end
    end

    // Bundled-data handshake. Freeze each sample until acknowledgement
    // returns, so a multi-bit PC or counter cannot tear across clocks.
    // Both sides run continuously, including while the console is reset.
    reg publish=0,ack=0;
    reg [2:0] publish_sync=0,ack_sync=0;
    reg [88:0] sample=0;
    always @(posedge clk) begin
        ack_sync<={ack_sync[1:0],ack};
        if(ack_sync[2]==publish) begin
            sample<={fault,sectors,pc,resets,steps};
            publish<=~publish;
        end
    end
    always @(posedge bridge_clk) begin
        publish_sync<={publish_sync[1:0],publish};
        if(publish_sync[2]!=ack) begin
            reads_q<={sample[88],7'd0,sample[87:64]};
            pc_q<=sample[63:32];
            cpu_q<=sample[31:0];
            ack<=publish_sync[2];
        end
    end
endmodule
