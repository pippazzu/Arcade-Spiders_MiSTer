// Simulation top: the core as sys_top.v sees it. emu (Arcade-Spiders.sv) with
// the real hps_io and arcade_video, and the game's own ROMs. The PLL and the
// sound board are left out: neither has a part in the picture.
module pll(input refclk, input rst, output outclk_0, output locked);
	assign outclk_0 = refclk;
	assign locked   = 1'b1;
endmodule

module spiders_sound_board
(
	input clk_sys, reset, ce_6m, ce_model,
	input [10:0] rom_snd_a, input rom_snd_we, input [7:0] rom_d,
	input [7:0] snd_ctrl, snd_cmd,
	output signed [15:0] audio
);
	assign audio = 16'sd0;
endmodule

module tb_shell
(
	input         clk,          // 44.8 MHz
	input  [15:0] io_din,
	input         io_strobe, io_uio, io_fpga,
	output [15:0] io_dout,
	output        ce, hs, vs, de,
	output [23:0] rgb,
	output        dv_open       // Direct Video passes this line on
);
	wire [45:0] HPS_BUS;
	wire        hs_emu, vs_emu;

	// sys_top.v corrects the sync polarity and hands the picture to hps_io
	// for measuring. Its 100 MHz clock is clk here.
	sync_fix sync_h(clk, hs_emu, hs);
	sync_fix sync_v(clk, vs_emu, vs);
	assign HPS_BUS[45:38] = {1'b0, 1'b0, clk, clk, ce, de, hs, vs};
	assign HPS_BUS[35:33] = {io_fpga, io_uio, io_strobe};
	assign HPS_BUS[31:16] = io_din;
	assign io_dout = HPS_BUS[15:0];

	emu emu(.CLK_50M(clk), .RESET(1'b0), .HPS_BUS(HPS_BUS), .CE_PIXEL(ce), .DDRAM_BUSY(1'b0),
		.VGA_HS(hs_emu), .VGA_VS(vs_emu), .VGA_DE(de), .VGA_R(rgb[23:16]), .VGA_G(rgb[15:8]), .VGA_B(rgb[7:0]));

	initial begin
		$readmemh("roms/main.hex", emu.main.rom_main.mem);
		$readmemh("roms/gfx.hex",  emu.main.rom_gfx.mem);
	end

	// The rows Direct Video shows: the rule of sys_top.v ("vde"), copied. It
	// closes three lines before the vertical sync.
	reg [12:0] vsz = 0, vcnt = 0, vcnt_l = 0, vcnt_ll = 0;
	reg        old_hs = 0, old_vs = 0, vde = 0;
	assign dv_open = vde;
	always @(posedge clk) if (ce) begin
		old_hs <= hs;
		if (~old_hs & hs) begin
			old_vs <= vs;
			if (~&vcnt) vcnt <= vcnt + 1'd1;
			if (~old_vs & vs) begin
				if (vcnt != vcnt_ll || vcnt < vcnt_l) vsz <= vcnt;
				vcnt_l  <= vcnt;
				vcnt_ll <= vcnt_l;
			end
			if (old_vs & ~vs) vcnt <= 0;
			if (vcnt == 1) vde <= 1;
			if (vcnt == vsz - 3) vde <= 0;
		end
	end
endmodule
