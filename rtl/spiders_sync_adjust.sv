//============================================================================
//  Spiders - picture position and sync width for analog video
//
//  Not on the original board. The picture is moved by moving the syncs; the
//  pixels and the blanking are left alone, so the scaled HDMI picture stays
//  where it is.
//
//  The game programs the MC6845 like this (5.6 MHz pixels, lines of 360,
//  276 lines):
//      horizontal: 256 visible, 40 front porch, 56 sync (10 us), 8 back porch
//      vertical:   224 visible,  0 front porch,  8 sync,        44 back porch
//
//  hpos  pixels, signed, positive = picture to the right (earlier sync)
//        +31 (9 pixels of front porch left) .. -32 (24 pixels of sync left)
//  vpos  lines, 0..31, picture up (later sync). There is no front porch to
//        move it down.
//  short_sync  26 pixels (4.6 us, the usual 15 kHz width) instead of 56.
//        The front edge of the sync stays where it is.
//
//  When the sync is moved towards the picture its tail is cut off, so that the
//  original 8 pixels of back porch are kept.
//
//  The game's own position DIP switches (DSW3) still work and add to this.
//  "Vertical Adjust" moves the vertical sync by rows of 8 lines (R7).
//  "Horizontal Adjust" changes the width of the horizontal sync, 3 to 10
//  characters (R3); from 8 characters on, the sync runs into the next line.
//  That is why the sync is measured here and not assumed.
//
//  With everything at 0 the horizontal sync is the original one, and the
//  vertical sync is the original one after sys/arcade_video.v has re-timed it
//  to the horizontal sync.
//============================================================================

module spiders_sync_adjust
(
	input              clk_sys,
	input              ce_pix,

	input signed [5:0] hpos,
	input        [4:0] vpos,
	input              short_sync,

	input              hblank,
	input              hsync_in,
	input              vsync_in,

	output reg         hsync_out,
	output             vsync_out
);

localparam [9:0] SHORT_SYNC = 10'd26;
localparam [9:0] BACK_PORCH = 10'd8;

reg  [9:0] hcnt;
reg        hblank_d, hsync_d;

// Column of the pixel at the inputs. 0 is the first visible one.
wire       line_start = hblank_d & ~hblank;
wire [9:0] col        = line_start ? 10'd0 : hcnt + 10'd1;

// The original sync and the line length, measured on every line.
reg  [9:0] hs_start, hs_len, hs_cnt, line_len;

wire [9:0] orig_end  = hs_start + hs_len;           // can be past the end of the line
wire [9:0] porch_end = line_len - BACK_PORCH;
wire [9:0] new_start = hs_start - {{4{hpos[5]}}, hpos};
reg  [9:0] end_limit, room, want, win_start, width;

always @(posedge clk_sys) begin
	win_start <= new_start;
	end_limit <= (orig_end > porch_end) ? orig_end : porch_end;
	room      <= end_limit - win_start;
	want      <= (short_sync && hs_len > SHORT_SYNC) ? SHORT_SYNC : hs_len;
	width     <= (want > room) ? room : want;
end

// The output register adds one pixel, so it looks one column ahead.
wire [9:0] col_next = col + 10'd1;
reg  [9:0] hold;

always @(posedge clk_sys) begin
	if (ce_pix) begin
		hcnt     <= col;
		hblank_d <= hblank;
		hsync_d  <= hsync_in;

		if (line_start) line_len <= hcnt + 10'd1;

		if (hsync_in & ~hsync_d) begin
			hs_start <= col;
			hs_cnt   <= 10'd1;
		end
		else if (hsync_in) hs_cnt <= hs_cnt + 10'd1;
		else if (hsync_d)  hs_len <= hs_cnt;

		if (col_next == win_start && width != 10'd0) begin
			hsync_out <= 1'b1;
			hold      <= width - 10'd1;
		end
		else if (hold != 10'd0) hold <= hold - 10'd1;
		else hsync_out <= 1'b0;
	end
end

// Vertical sync, delayed by whole lines. It changes at the start of a line,
// well before the horizontal sync that arcade_video samples it with.
reg [31:0] vs_line;

always @(posedge clk_sys)
	if (ce_pix && line_start) vs_line <= {vs_line[30:0], vsync_in};

assign vsync_out = vs_line[vpos];

endmodule
