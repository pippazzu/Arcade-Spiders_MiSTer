// Simulation top: sound board alone. The main board's two PIA3 ports are inputs.
module tb_sound #(parameter MAME_COMPAT = 0)
(
	input        clk,          // 44.8 MHz
	input        clk_reset,
	input        reset,
	input  [7:0] snd_ctrl,
	input  [7:0] snd_cmd,
	output signed [15:0] audio,
	output [31:0] ecyc_o
);

wire ce_11m2, ce_5m6, ce_2m8, ce_2m8_q, ce_700k, ce_6m;

spiders_clocks clocks
(
	.clk_sys(clk),
	.reset(clk_reset),
	.ce_11m2(ce_11m2),
	.ce_5m6(ce_5m6),
	.ce_2m8(ce_2m8),
	.ce_2m8_q(ce_2m8_q),
	.ce_700k(ce_700k),
	.ce_6m(ce_6m)
);

spiders_sound_board #(.MAME_COMPAT(MAME_COMPAT)) snd
(
	.clk_sys(clk),
	.reset(reset),
	.ce_6m(ce_6m),
	.ce_model(ce_700k),
	.rom_snd_a(11'd0),
	.rom_snd_we(1'b0),
	.rom_d(8'd0),
	.snd_ctrl(snd_ctrl),
	.snd_cmd(snd_cmd),
	.audio(audio)
);

initial begin
	$readmemh("roms/snd.hex", snd.rom.mem);
	// +fastboot shortens the program's 4.2 s start-up delay to 0.7 s, for tests
	// that only look at the sound. Not for checks of the CPU's timing.
	if ($test$plusargs("fastboot")) snd.rom.mem[11'h484] = 8'h01;
end

// Log, with the time in E cycles since reset: PIA4 writes ("P"), PIA4 port A
// reads ("R") and the rising edge of the CPU interrupt line ("I").
reg [31:0] ecyc = 0;
reg        irq_old = 0;
assign ecyc_o = ecyc;
always @(posedge clk) begin
	if (reset) ecyc <= 0;
	else if (snd.ce_e) begin
		ecyc <= ecyc + 1;
		if (snd.pia_sel & snd.vma & ~snd.rnw) $display("P %0d %0d %02x", ecyc, snd.a[1:0], snd.wd);
		if (snd.pia_sel & snd.vma &  snd.rnw & (snd.a[1:0] == 2'd0)) $display("R %0d %02x", ecyc, snd.pia_q);
	end
	irq_old <= snd.cpu_irq;
	if (snd.cpu_irq & ~irq_old) $display("I %0d", ecyc);
end

endmodule
