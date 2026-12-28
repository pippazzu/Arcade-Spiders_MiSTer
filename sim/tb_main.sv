// Simulation top: clock enables + main board, ROMs loaded from hex files.
module tb_main
(
	input        clk,          // 44.8 MHz
	input        clk_reset,
	input        reset,
	input  [7:0] in0,
	input  [3:0] in1,
	input  [7:0] dsw1,
	input  [7:0] dsw2,
	input  [7:0] dsw3,
	output       ce_pix,
	output [2:0] rgb,
	output       hblank,
	output       vblank,
	output       hsync,
	output       vsync,
	output [7:0] snd_ctrl,
	output [7:0] snd_cmd,
	output [15:0] pc,
	output       irq_n,
	output       firq_n,
	output       flip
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

assign ce_pix = ce_5m6;

spiders_main main
(
	.clk_sys(clk),
	.reset(reset),
	.ce_pix(ce_5m6),
	.ce_e(ce_2m8),
	.ce_q(ce_2m8_q),
	.ce_char(ce_700k),
	.rom_main_a(14'd0),
	.rom_main_we(1'b0),
	.rom_gfx_a(15'd0),
	.rom_gfx_we(1'b0),
	.rom_d(8'd0),
	.in0(in0),
	.in1(in1),
	.xhatch(1'b0),
	.dsw1(dsw1),
	.dsw2(dsw2),
	.dsw3(dsw3),
	.rgb(rgb),
	.hblank(hblank),
	.vblank(vblank),
	.hsync(hsync),
	.vsync(vsync),
	.snd_ctrl(snd_ctrl),
	.snd_cmd(snd_cmd)
);

assign pc     = main.cpu.pc;
assign irq_n  = main.irq_n;
assign firq_n = main.firq_n;
assign flip   = main.flip;

initial begin
	$readmemh("roms/main.hex", main.rom_main.mem);
	$readmemh("roms/gfx.hex",  main.rom_gfx.mem);
end

// I/O write log
integer nlog = 0;
always @(posedge clk) begin
	if (main.wr & main.io_sel & ~reset) begin
		if (nlog < 400 || main.crtc_sel) $display("%0t W %04x = %02x", $time, main.a, main.wd);
		nlog <= nlog + 1;
	end
end

endmodule
