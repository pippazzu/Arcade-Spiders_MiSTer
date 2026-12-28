//============================================================================
//  Spiders - main board
//
//  MC6809 at 2.8 MHz, 48K of RAM that is also the 3-plane bitmap, 16K of
//  program ROM, three MC6821 PIAs, an MC6845 CRTC and 28K of graphics ROM
//  that the CPU reads through PIA2.
//
//  Memory map (MAME, spiders.cpp):
//    $0000-$BFFF  RAM (plane 0 at $0000, plane 1 at $4000, plane 2 at $8000)
//    $C000-$C001  MC6845
//    $C020-$C027  NVRAM
//    $C044-$C047  PIA1  controls
//    $C048-$C04B  PIA2  graphics ROM port, vertical blank, flip (RS0/RS1 swapped)
//    $C050-$C053  PIA3  sound board
//    $C060 $C080 $C0A0  DIP switches 1, 2, 3
//    $C100-$FFFF  program ROM
//
//  FOLLOWS MAME: the available schematic is unreadable, so the address decoding,
//  the PIA pin assignments, the graphics ROM port and the IC60 timing below
//  are taken from MAME's spiders driver. Each such place is marked "MAME".
//
//  Bus timing: one CPU cycle is 16 clk_sys periods and ends on ce_e. The CPU
//  address, data and R/W are registered every clk_sys and everything on the
//  bus uses the registered copy, which is stable for the last 15 periods of
//  the cycle. Writes and read side effects happen on the ce_e clock edge.
//============================================================================

module spiders_main
(
	input         clk_sys,     // 44.8 MHz
	input         reset,       // synchronous to clk_sys

	input         ce_pix,      // 5.6 MHz pixel clock
	input         ce_e,        // 2.8 MHz, falling edge of the 6809 E clock
	input         ce_q,        // 2.8 MHz, falling edge of the 6809 Q clock
	input         ce_char,     // 700 kHz MC6845 character clock

	// ROM download (clk_sys)
	input  [13:0] rom_main_a,
	input         rom_main_we,
	input  [14:0] rom_gfx_a,
	input         rom_gfx_we,
	input   [7:0] rom_d,

	// Controls, active high
	input   [7:0] in0,         // PIA1 port A
	input   [3:0] in1,         // PIA1 port B, low nibble
	input         xhatch,      // PS1, crosshatch test, 1 = pressed
	input   [7:0] dsw1,
	input   [7:0] dsw2,
	input   [7:0] dsw3,

	// Video
	output  [2:0] rgb,         // {B,G,R}
	output        hblank,
	output        vblank,
	output        hsync,
	output        vsync,

	// To the sound board (PIA3)
	output  [7:0] snd_ctrl,    // port A
	output  [7:0] snd_cmd      // port B
);

///////////////////////   CPU   //////////////////////////////////

wire [15:0] cpu_a;
wire  [7:0] cpu_do;
wire        cpu_rnw;
reg   [7:0] cpu_di;
reg         irq_n, firq_n;

mc6809i cpu
(
	.D(cpu_di),
	.DOut(cpu_do),
	.ADDR(cpu_a),
	.RnW(cpu_rnw),
	.clk(clk_sys),
	.cen_E(ce_e),
	.cen_Q(ce_q),
	.BS(),
	.BA(),
	.nIRQ(irq_n),
	.nFIRQ(firq_n),
	.nNMI(1'b1),
	.AVMA(),
	.BUSY(),
	.LIC(),
	.nHALT(1'b1),
	.nRESET(~reset),
	.nDMABREQ(1'b1),
	.OP(),
	.RegData(),
	.RegData6309()
);

// Registered copy of the bus.
reg [15:0] a;
reg  [7:0] wd;
reg        rnw;
always @(posedge clk_sys) begin
	a   <= cpu_a;
	wd  <= cpu_do;
	rnw <= cpu_rnw;
end

wire wr = ce_e & ~rnw;     // write strobe, last clk_sys period of the cycle
wire rd = ce_e &  rnw;     // read strobe, for reads that have side effects

///////////////////////   ADDRESS DECODE (MAME)   ////////////////

wire ram0_sel = (a[15:14] == 2'b00);
wire ram1_sel = (a[15:14] == 2'b01);
wire ram2_sel = (a[15:14] == 2'b10);
wire io_sel   = (a[15:8]  == 8'hC0);
wire rom_sel  = (a[15:14] == 2'b11) & ~io_sel;

wire crtc_sel = io_sel & (a[7:1] == 7'b0000_000);    // $C000-$C001
wire nv_sel   = io_sel & (a[7:3] == 5'b0010_0);      // $C020-$C027
wire pia1_sel = io_sel & (a[7:2] == 6'b0100_01);     // $C044-$C047
wire pia2_sel = io_sel & (a[7:2] == 6'b0100_10);     // $C048-$C04B
wire pia3_sel = io_sel & (a[7:2] == 6'b0101_00);     // $C050-$C053
wire dsw1_sel = io_sel & (a[7:0] == 8'h60);
wire dsw2_sel = io_sel & (a[7:0] == 8'h80);
wire dsw3_sel = io_sel & (a[7:0] == 8'hA0);

///////////////////////   RAM AND ROM   //////////////////////////

wire [13:0] vram_a;
wire  [7:0] ram0_q, ram1_q, ram2_q;
wire  [7:0] vid0_q, vid1_q, vid2_q;

spiders_dpram #(14) ram0
(
	.clk(clk_sys),
	.a_a(a[13:0]), .d_a(wd),   .we_a(wr & ram0_sel), .q_a(ram0_q),
	.a_b(vram_a),  .d_b(8'd0), .we_b(1'b0),          .q_b(vid0_q)
);

spiders_dpram #(14) ram1
(
	.clk(clk_sys),
	.a_a(a[13:0]), .d_a(wd),   .we_a(wr & ram1_sel), .q_a(ram1_q),
	.a_b(vram_a),  .d_b(8'd0), .we_b(1'b0),          .q_b(vid1_q)
);

spiders_dpram #(14) ram2
(
	.clk(clk_sys),
	.a_a(a[13:0]), .d_a(wd),   .we_a(wr & ram2_sel), .q_a(ram2_q),
	.a_b(vram_a),  .d_b(8'd0), .we_b(1'b0),          .q_b(vid2_q)
);

// Program ROM: sp-ic74, 73, 72, 71 at $C000-$FFFF. $C000-$C0FF is hidden
// behind the I/O area.
wire [7:0] rom_q;

spiders_dpram #(14) rom_main
(
	.clk(clk_sys),
	.a_a(rom_main_a), .d_a(rom_d), .we_a(rom_main_we), .q_a(),
	.a_b(a[13:0]),    .d_b(8'd0),  .we_b(1'b0),        .q_b(rom_q)
);

// NVRAM, 8 bytes. MAME: plain RAM that starts as zero. Its contents are not saved.
reg [7:0] nvram[0:7];
reg [7:0] nv_q;
integer i;
initial for (i = 0; i < 8; i = i + 1) nvram[i] = 8'd0;

always @(posedge clk_sys) begin
	if (wr & nv_sel) nvram[a[2:0]] <= wd;
	nv_q <= nvram[a[2:0]];
end

///////////////////////   PIA1 - controls   //////////////////////
//
// MAME: PA = IN0, PB = IN1, CA1 = coin (PA1), CA2 = service 1 (PA0),
// CB1 = PS1 crosshatch switch (low when pressed), CB2 not connected.

wire [7:0] pia1_q;
wire       pia1_irqa, pia1_irqb;

pia6821 pia1
(
	.clk(clk_sys),
	.rst(reset),
	.cs(pia1_sel & ce_e),
	.rw(rnw),
	.addr(a[1:0]),
	.data_in(wd),
	.data_out(pia1_q),
	.irqa(pia1_irqa),
	.irqb(pia1_irqb),
	.pa_i(in0),
	.pa_o(),
	.pa_oe(),
	.pa_ddr_ovrd(8'hFF),
	.ca1(in0[1]),
	.ca2_i(in0[0]),
	.ca2_o(),
	.ca2_oe(),
	.pb_i({4'b0000, in1}),
	.pb_o(),
	.pb_oe(),
	.cb1(~xhatch),
	.cb2_i(1'b0),
	.cb2_o(),
	.cb2_oe()
);

///////////////////////   PIA2 - graphics ROM port   /////////////
//
// MAME: register select lines are swapped (RS0 = A1, RS1 = A0).
//   PA  in   graphics ROM data
//   PB  out  bit 7 mode (0 = set address, 1 = read), bits 5-4 nibble select,
//            bits 3-0 address nibble, inverted
//   CA1 in   IC60 (74123) output
//   CB2 out  flip screen
//   IRQA -> FIRQ, IRQB -> IRQ

wire [1:0] pia2_rs = {a[0], a[1]};
wire [7:0] pia2_q;
wire       pia2_irqa, pia2_irqb;
wire [7:0] pia2_pb;
wire       pia2_cb2, pia2_cb2_oe;
wire [7:0] gfx_port;
wire       ic60_q;

pia6821 pia2
(
	.clk(clk_sys),
	.rst(reset),
	.cs(pia2_sel & ce_e),
	.rw(rnw),
	.addr(pia2_rs),
	.data_in(wd),
	.data_out(pia2_q),
	.irqa(pia2_irqa),
	.irqb(pia2_irqb),
	.pa_i(gfx_port),
	.pa_o(),
	.pa_oe(),
	.pa_ddr_ovrd(8'hFF),
	.ca1(ic60_q),
	.ca2_i(1'b1),
	.ca2_o(),
	.ca2_oe(),
	.pb_i(8'hFF),
	.pb_o(pia2_pb),
	.pb_oe(),
	.cb1(1'b1),
	.cb2_i(1'b0),
	.cb2_o(pia2_cb2),
	.cb2_oe(pia2_cb2_oe)
);

// CB2 is an input after reset; the screen is not flipped then (MAME).
wire flip = pia2_cb2 & pia2_cb2_oe;

// The PIA core does not say when port A is read, so that is decoded here.
// Address 0 is port A only while bit 2 of control register A is set;
// otherwise it is the direction register. cra2 shadows that bit.
reg cra2;
always @(posedge clk_sys) begin
	if (reset) cra2 <= 1'b0;
	else if (wr & pia2_sel & (pia2_rs == 2'b01)) cra2 <= wd[2];
end

wire gfx_rd = rd & pia2_sel & (pia2_rs == 2'b00) & cra2;

// Graphics ROM address counter (MAME: gfx_rom_r). Every read of port A
// either loads one nibble of the address (mode 0) or steps the address
// (mode 1). The address is not cleared by reset.
wire       gfx_mode  =  pia2_pb[7];
wire [1:0] gfx_latch =  pia2_pb[5:4];
wire [3:0] gfx_nib   = ~pia2_pb[3:0];
reg [15:0] gfx_a;

always @(posedge clk_sys) begin
	if (gfx_rd) begin
		if (gfx_mode) gfx_a <= gfx_a + 16'd1;
		else case (gfx_latch)
			2'd0: gfx_a[3:0]   <= gfx_nib;
			2'd1: gfx_a[7:4]   <= gfx_nib;
			2'd2: gfx_a[11:8]  <= gfx_nib;
			2'd3: gfx_a[15:12] <= gfx_nib;
		endcase
	end
end

// sp-ic33, 25, 24, 23, 22, 21, 20 at $0000-$6FFF; the rest reads as zero (MAME).
wire [7:0] gfx_q;

spiders_dpram #(15) rom_gfx
(
	.clk(clk_sys),
	.a_a(rom_gfx_a),   .d_a(rom_d), .we_a(rom_gfx_we), .q_a(),
	.a_b(gfx_a[14:0]), .d_b(8'd0),  .we_b(1'b0),       .q_b(gfx_q)
);

wire gfx_populated = ~gfx_a[15] & (gfx_a[14:12] != 3'd7);
assign gfx_port = (gfx_mode & gfx_populated) ? gfx_q : 8'h00;

///////////////////////   PIA3 - sound board   ///////////////////
//
// MAME: PA = sound enables, PB = command byte to the sound CPU.

wire [7:0] pia3_q;
wire       pia3_irqa, pia3_irqb;

pia6821 pia3
(
	.clk(clk_sys),
	.rst(reset),
	.cs(pia3_sel & ce_e),
	.rw(rnw),
	.addr(a[1:0]),
	.data_in(wd),
	.data_out(pia3_q),
	.irqa(pia3_irqa),
	.irqb(pia3_irqb),
	.pa_i(8'hFF),
	.pa_o(snd_ctrl),
	.pa_oe(),
	.pa_ddr_ovrd(8'h00),
	.ca1(1'b1),
	.ca2_i(1'b1),
	.ca2_o(),
	.ca2_oe(),
	.pb_i(8'hFF),
	.pb_o(snd_cmd),
	.pb_oe(),
	.cb1(1'b1),
	.cb2_i(1'b0),
	.cb2_o(),
	.cb2_oe()
);

///////////////////////   INTERRUPTS (MAME)   ////////////////////

always @(posedge clk_sys) begin
	irq_n  <= ~(pia1_irqa | pia1_irqb | pia2_irqb | pia3_irqa | pia3_irqb);
	firq_n <= ~pia2_irqa;
end

///////////////////////   VIDEO   ////////////////////////////////

wire [7:0] crtc_q;
wire       crtc_de;

spiders_video video
(
	.clk_sys(clk_sys),
	.reset(reset),
	.ce_pix(ce_pix),
	.ce_char(ce_char),

	.crtc_cs(crtc_sel),
	.crtc_wr(ce_e),
	.crtc_rnw(rnw),
	.crtc_rs(a[0]),
	.crtc_din(wd),
	.crtc_dout(crtc_q),

	.flip(flip),

	.vram_a(vram_a),
	.vram_d0(vid0_q),
	.vram_d1(vid1_q),
	.vram_d2(vid2_q),

	.rgb(rgb),
	.hblank(hblank),
	.vblank(vblank),
	.hsync(hsync),
	.vsync(vsync),

	.crtc_de(crtc_de)
);

// IC60, 74123 retriggerable one-shot (MAME). It is triggered by the falling
// edge of the CRTC display enable. Pulse width 0.32 x 22k x 0.01uF = 70.4 us,
// which is longer than one line (64.3 us), so the output stays high through
// the visible lines and falls about one line into the vertical blank.
// 70.4 us x 44.8 MHz = 3154 clk_sys periods.
localparam [11:0] IC60_TICKS = 12'd3154;

reg [11:0] ic60_cnt;
reg        de_old;

always @(posedge clk_sys) begin
	de_old <= crtc_de;
	if (reset)                  ic60_cnt <= 12'd0;
	else if (de_old & ~crtc_de) ic60_cnt <= IC60_TICKS;
	else if (ic60_cnt != 12'd0) ic60_cnt <= ic60_cnt - 12'd1;
end

assign ic60_q = (ic60_cnt != 12'd0);

///////////////////////   CPU DATA IN   //////////////////////////

always @(*) begin
	cpu_di = 8'h00;                       // unmapped reads as zero (MAME)
	if      (ram0_sel) cpu_di = ram0_q;
	else if (ram1_sel) cpu_di = ram1_q;
	else if (ram2_sel) cpu_di = ram2_q;
	else if (rom_sel)  cpu_di = rom_q;
	else if (crtc_sel) cpu_di = crtc_q;
	else if (nv_sel)   cpu_di = nv_q;
	else if (pia1_sel) cpu_di = pia1_q;
	else if (pia2_sel) cpu_di = pia2_q;
	else if (pia3_sel) cpu_di = pia3_q;
	else if (dsw1_sel) cpu_di = dsw1;
	else if (dsw2_sel) cpu_di = dsw2;
	else if (dsw3_sel) cpu_di = dsw3;
end

endmodule
