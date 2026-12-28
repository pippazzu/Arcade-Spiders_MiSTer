//============================================================================
//  Spiders - sound board A-42
//
//  MC6802 with a 2K ROM and one MC6821 (PIA4), a 6 MHz crystal with dividers,
//  the web tone counter, the noise shift register, and the analog voices
//  (rtl/sound/spiders_sound.v).
//
//  Sound CPU memory map (MAME, spiders.cpp):
//    $0000-$007F  RAM inside the 6802
//    $0080-$0083  PIA4
//    $F800-$FFFF  ROM (sp-ic3)
//
//  PIA4 (MAME):
//    PA7-PA3 in   command from the main board (PIA3 PB7-PB3)
//    CA1     in   command bit 7; its edge interrupts the sound CPU
//    PA2-PA0 out  4066 switches on the web tone DAC
//    PB7-PB0 out  preset of the web tone counter
//  The five voice enables come straight from the main board (PIA3 PA4-PA0)
//  and do not pass through the sound CPU.
//
//  Clocks, all derived from the 6 MHz crystal (ce_6m):
//    6 MHz / 8     750 kHz   6802 E clock (the 6802 divides its 3 MHz input by 4)
//    6 MHz / 2     3 MHz     noise shift register (MAME: "should be 3 MHz")
//    6 MHz / 1600  3.75 kHz  noise sample clock (IC7 74LS390, IC11a 74LS393)
//    6 MHz / 20    300 kHz   web tone counter (IC7b QA)
//
//  WEB TONE CLOCK: the clock pin cannot be read on the schematic and MAME uses
//  6 MHz / 21. The start-of-game melody in a recording of a real cabinet (see
//  docs/HARDWARE.md) gives 20.00 +/- 0.01 in three places, and / 20
//  is a tap of the divider chain.
//============================================================================

module spiders_sound_board
#(
	parameter         MAME_COMPAT = 0,    // 1 = analog model exactly as MAME (for comparison runs)
	parameter integer WEB_DIV     = MAME_COMPAT ? 21 : 20
)
(
	input         clk_sys,      // 44.8 MHz
	input         reset,        // synchronous to clk_sys

	input         ce_6m,        // 6 MHz crystal
	input         ce_model,     // analog model step: clk_sys / 64, exactly periodic

	// ROM download (clk_sys)
	input  [10:0] rom_snd_a,
	input         rom_snd_we,
	input   [7:0] rom_d,

	// From the main board (PIA3)
	input   [7:0] snd_ctrl,     // port A: voice enables
	input   [7:0] snd_cmd,      // port B: command

	output signed [15:0] audio
);

///////////////////////   CLOCK DIVIDERS   ///////////////////////

reg  [2:0] div8;
reg [10:0] div1600;
reg  [4:0] divweb;
reg        ce_e, ce_3m, ce_3k75, ce_web;

always @(posedge clk_sys) begin
	ce_e    <= 1'b0;
	ce_3m   <= 1'b0;
	ce_3k75 <= 1'b0;
	ce_web  <= 1'b0;

	if (reset) begin
		div8    <= 3'd0;
		div1600 <= 11'd0;
		divweb  <= 5'd0;
	end
	else if (ce_6m) begin
		div8  <= div8 + 3'd1;
		ce_e  <= (div8 == 3'd7);
		ce_3m <= div8[0];

		if (div1600 == 11'd1599) begin
			div1600 <= 11'd0;
			ce_3k75 <= 1'b1;
		end
		else div1600 <= div1600 + 11'd1;

		if (divweb == WEB_DIV - 1) begin
			divweb <= 5'd0;
			ce_web <= 1'b1;
		end
		else divweb <= divweb + 5'd1;
	end
end

///////////////////////   SOUND CPU   ////////////////////////////
//
// cpu68 changes state on the falling edge of its clock and has no clock
// enable, only "hold". It is given the inverted clk_sys, so that it changes
// on the rising edge like everything else, and is held except on ce_e.
// One state of this core is one E cycle.

wire [15:0] cpu_a;
wire  [7:0] cpu_do;
wire        cpu_rw, cpu_vma;
reg   [7:0] cpu_di;
reg         cpu_irq;

cpu68 cpu
(
	.clk(~clk_sys),
	.rst(reset),
	.rw(cpu_rw),
	.vma(cpu_vma),
	.address(cpu_a),
	.data_in(cpu_di),
	.data_out(cpu_do),
	.hold(~ce_e),
	.halt(1'b0),
	.irq(cpu_irq),
	.nmi(1'b0),
	.test_alu(),
	.test_cc()
);

// Registered copy of the bus (same scheme as the main board).
reg [15:0] a;
reg  [7:0] wd;
reg        rnw, vma;
always @(posedge clk_sys) begin
	a   <= cpu_a;
	wd  <= cpu_do;
	rnw <= cpu_rw;
	vma <= cpu_vma;
end

wire wr = ce_e & vma & ~rnw;

wire ram_sel = (a[15:7] == 9'b0000_0000_0);          // $0000-$007F
wire pia_sel = (a[15:2] == 14'b0000_0000_1000_00);   // $0080-$0083
wire rom_sel = (a[15:11] == 5'b11111);               // $F800-$FFFF

reg [7:0] ram[0:127];
reg [7:0] ram_q;
always @(posedge clk_sys) begin
	if (wr & ram_sel) ram[a[6:0]] <= wd;
	ram_q <= ram[a[6:0]];
end

wire [7:0] rom_q;
spiders_dpram #(11) rom
(
	.clk(clk_sys),
	.a_a(rom_snd_a), .d_a(rom_d), .we_a(rom_snd_we), .q_a(),
	.a_b(a[10:0]),   .d_b(8'd0),  .we_b(1'b0),       .q_b(rom_q)
);

///////////////////////   PIA4   /////////////////////////////////

wire [7:0] pia_q;
wire       pia_irqa;
wire [7:0] pia_pa_o, pia_pa_oe, pia_pb_o, pia_pb_oe;

// A PIA pin that is still an input (after reset, until the program sets the
// direction registers, about 4 s on this board) does not drive its line. Port
// A has pull-ups and the LS161 preset inputs on port B float high, so both
// read as 1 here: preset $FF, which keeps the web tone silent.
wire [7:0] pia_pa = pia_pa_o | ~pia_pa_oe;
wire [7:0] pia_pb = pia_pb_o | ~pia_pb_oe;

pia6821 pia4
(
	.clk(clk_sys),
	.rst(reset),
	.cs(pia_sel & vma & ce_e),
	.rw(rnw),
	.addr(a[1:0]),
	.data_in(wd),
	.data_out(pia_q),
	.irqa(pia_irqa),
	.irqb(),
	.pa_i({snd_cmd[7:3], 3'b000}),
	.pa_o(pia_pa_o),
	.pa_oe(pia_pa_oe),
	.pa_ddr_ovrd(8'hF8),
	.ca1(snd_cmd[7]),
	.ca2_i(1'b1),
	.ca2_o(),
	.ca2_oe(),
	.pb_i(8'hFF),
	.pb_o(pia_pb_o),
	.pb_oe(pia_pb_oe),
	.cb1(1'b1),
	.cb2_i(1'b0),
	.cb2_o(),
	.cb2_oe()
);

always @(posedge clk_sys) cpu_irq <= pia_irqa;

always @(*) begin
	cpu_di = 8'hFF;
	if      (ram_sel) cpu_di = ram_q;
	else if (pia_sel) cpu_di = pia_q;
	else if (rom_sel) cpu_di = rom_q;
end

///////////////////////   WEB TONE COUNTER   /////////////////////
//
// IC2 + IC4 (74LS161): an 8-bit counter that reloads from PIA4 port B when
// it reaches $FF. Each reload clocks IC11b (74LS393), whose four outputs
// drive the DAC. With a preset of $FF the carry output never drops, IC11b
// gets no clock and the tone stops.

reg [7:0] web_cnt;
reg [3:0] web_q;

always @(posedge clk_sys) begin
	if (reset) begin
		web_cnt <= 8'd0;
		web_q   <= 4'd0;
	end
	else if (ce_web) begin
		if (web_cnt == 8'hFF) begin
			web_cnt <= pia_pb;
			if (pia_pb != 8'hFF) web_q <= web_q + 4'd1;
		end
		else web_cnt <= web_cnt + 8'd1;
	end
end

///////////////////////   NOISE   ////////////////////////////////
//
// IC13 + IC19 (74LS164), IC18a (74LS74), IC12 (74LS86); IC18b samples it at
// 3.75 kHz. Same circuit as Galaxian's.

wire noise;

snd_lfsr_noise noise_gen
(
	.clk(clk_sys),
	.rst(reset),
	.shift_ce(ce_3m),
	.sample_ce(ce_3k75),
	.noise(noise)
);

///////////////////////   ANALOG VOICES   ////////////////////////

spiders_sound #(
	.CLK_HZ(44800000),
	.CE_DIV(64),
	.OUT_GAIN(MAME_COMPAT ? 4096 : 8192),   // counts per volt; sim/compare.py expects 4096 from the MAME build
	.MAME(MAME_COMPAT)
) analog
(
	.clk(clk_sys),
	.rst(reset),
	.ce(ce_model),

	.web_q(web_q),
	.web_en(pia_pa[2:0]),
	.noise(noise),

	.fire_en(snd_ctrl[4]),
	.expl_en(snd_ctrl[3]),
	.swexpl_en(snd_ctrl[2]),
	.sweb_en(snd_ctrl[1]),
	.x_en(snd_ctrl[0]),

	.snd_out(audio)
);

endmodule
