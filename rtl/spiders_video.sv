//============================================================================
//  Spiders - video
//
//  An MC6845 addresses a 3-plane bitmap. One CRTC character is 8 pixels:
//  the character clock is 700 kHz and the pixel clock is 5.6 MHz.
//
//  Video RAM address (MAME, spiders.cpp, crtc_update_row):
//      A13..A8 = MA10..MA5,  A7..A5 = RA2..RA0,  A4..A0 = MA4..MA0
//  Flip screen (PIA2 CB2) inverts all 14 address bits and reverses the
//  shift direction. Each plane drives one gun: plane 0 = red, plane 1 = green,
//  plane 2 = blue.
//
//  FOLLOWS MAME: the address wiring, the bit order and the flip behaviour are
//  taken from MAME, because the available schematic is unreadable here.
//
//  The picture leaves this module one character plus one pixel later than the
//  CRTC signals; the syncs and blanking are delayed by the same amount.
//============================================================================

module spiders_video
(
	input             clk_sys,
	input             reset,
	input             ce_pix,     // 5.6 MHz
	input             ce_char,    // 700 kHz, on the same clock as a ce_pix

	// CPU bus
	input             crtc_cs,    // level, for reads
	input             crtc_wr,    // one clk_sys strobe at the end of a write cycle
	input             crtc_rnw,
	input             crtc_rs,
	input       [7:0] crtc_din,
	output      [7:0] crtc_dout,

	input             flip,

	// video RAM, read side (data one clock after the address)
	output     [13:0] vram_a,
	input       [7:0] vram_d0,
	input       [7:0] vram_d1,
	input       [7:0] vram_d2,

	output reg  [2:0] rgb,        // {B,G,R}
	output reg        hblank,
	output reg        vblank,
	output reg        hsync,
	output reg        vsync,

	output            crtc_de     // undelayed display enable, to IC60 (74123)
);

wire [13:0] ma;
wire  [4:0] ra;
wire        crtc_hs, crtc_vs;

// Set as the UM6845 (type 0), which has the MC6845's registers and sync widths.
// It takes a write on every clock while selected, hence the strobe on ENABLE.
UM6845R crtc
(
	.CLOCK(clk_sys),
	.CLKEN(ce_char),
	.nCLKEN(1'b0),        // only for R6 writes in mid-picture on the Amstrad
	.nRESET(~reset),
	.CRTC_TYPE(1'b0),
	.ENABLE(crtc_cs & (crtc_rnw | crtc_wr)),
	.nCS(1'b0),
	.R_nW(crtc_rnw),
	.RS(crtc_rs),
	.DI(crtc_din),
	.DO(crtc_dout),
	.SNA_LOAD(1'b0),
	.SNA_ADDR(5'd0),
	.SNA_REGS(144'd0),
	.VSYNC(crtc_vs),
	.HSYNC(crtc_hs),
	.DE(crtc_de),
	.FIELD(),
	.CURSOR(),
	.MA(ma),
	.RA(ra)
);

wire [13:0] offs = {ma[10:5], ra[2:0], ma[4:0]};
assign vram_a = flip ? ~offs : offs;

// Shift registers. At a character boundary the CRTC moves on to the next
// character, and the three bytes it was pointing at are loaded.
reg [7:0] sh0, sh1, sh2;
reg       de_d, hs_d, vs_d, flip_d;

always @(posedge clk_sys) begin
	if (ce_pix) begin
		if (ce_char) begin
			sh0    <= vram_d0;
			sh1    <= vram_d1;
			sh2    <= vram_d2;
			de_d   <= crtc_de;
			hs_d   <= crtc_hs;
			vs_d   <= crtc_vs;
			flip_d <= flip;
		end
		else if (flip_d) begin
			sh0 <= {sh0[6:0], 1'b0};
			sh1 <= {sh1[6:0], 1'b0};
			sh2 <= {sh2[6:0], 1'b0};
		end
		else begin
			sh0 <= {1'b0, sh0[7:1]};
			sh1 <= {1'b0, sh1[7:1]};
			sh2 <= {1'b0, sh2[7:1]};
		end
	end
end

wire [2:0] pix = flip_d ? {sh2[7], sh1[7], sh0[7]} : {sh2[0], sh1[0], sh0[0]};

// Blanking. The MC6845 has one display enable output and no separate
// horizontal and vertical blanking, but the MiSTer video chain needs a
// horizontal blank on every line, including the lines in vertical blank.
// The columns where display enable rises and falls are measured from the
// horizontal sync on the visible lines and reused on the other lines. A line
// is in vertical blank when display enable stays low at the rising column.
reg [8:0] hpos, on_pos, off_pos;
reg       de_q;
wire [8:0] pos = (hs_d & ~hsync) ? 9'd0 : hpos + 9'd1;

always @(posedge clk_sys) begin
	if (ce_pix) begin
		de_q  <= de_d;
		hsync <= hs_d;
		vsync <= vs_d;
		rgb   <= de_d ? pix : 3'b000;
		hpos  <= pos;

		if (de_d & ~de_q) on_pos  <= pos;
		if (~de_d & de_q) off_pos <= pos;

		if ((de_d & ~de_q) || (pos == on_pos)) begin
			hblank <= 1'b0;
			vblank <= ~de_d;
		end
		else if ((~de_d & de_q) || (pos == off_pos)) begin
			hblank <= 1'b1;
		end
	end
end

endmodule
