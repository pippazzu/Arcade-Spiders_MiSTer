//============================================================================
//  Spiders - tells MiSTer when the picture has moved
//
//  Not on the original board. In Direct Video, MiSTer passes the place of the
//  picture between the syncs on to an external scaler, but it reads that place
//  again only when the picture changes size or new_vmode changes level. The
//  Video menu's position options and the game's own position DIP switches move
//  the syncs and leave the size alone.
//
//  So the place is measured here on every frame, on the signals that leave the
//  core and by the same rule as video_calc in sys/hps_io.sv: from the end of
//  the horizontal and of the vertical sync to the first visible pixel. If it
//  differs from the frame before, new_vmode changes level. MiSTer then waits 15
//  frames before it reads the new place.
//
//  video_calc looks at new_vmode once a frame and can miss a frame: when the
//  game moves the vertical sync while it is active, there are two pulses close
//  together, and sync_fix in sys_top.v inverts the sync until the next one. Two
//  changes with only that frame between them would cancel out, so there are at
//  least four frames from one change to the next.
//============================================================================

module spiders_new_vmode
(
	input      clk_vid,
	input      enable,       // Direct Video. Nothing else needs the place.

	input      de,
	input      hs,
	input      vs,

	output reg new_vmode
);

initial new_vmode = 1'b0;

reg        old_de, old_hs, old_vs;
reg        first;            // the first visible pixel of this frame is still to come
reg [15:0] h_cnt, h_pos;     // clocks since the end of the horizontal sync
reg  [7:0] v_cnt, v_pos;     // lines since the end of the vertical sync
reg  [1:0] hold;             // frames in which new_vmode has to stay as it is
reg        pending;          // the picture moved in one of them

initial {hold, pending} = 3'd0;

wire       moved = enable && (h_pos != h_cnt || v_pos != v_cnt);

always @(posedge clk_vid) begin
	old_de <= de;
	old_hs <= hs;
	old_vs <= vs;

	h_cnt <= h_cnt + 16'd1;
	if (old_hs & ~hs) begin
		h_cnt <= 16'd1;
		v_cnt <= v_cnt + 8'd1;
	end

	if (old_vs & ~vs) begin
		v_cnt <= 8'd0;
		first <= 1'b1;
	end
	else if (first & ~old_de & de) begin
		first <= 1'b0;
		h_pos <= h_cnt;
		v_pos <= v_cnt;
		if (hold != 2'd0) begin
			hold <= hold - 2'd1;
			if (moved) pending <= 1'b1;
		end
		else if (moved | pending) begin
			new_vmode <= ~new_vmode;
			pending   <= 1'b0;
			hold      <= 2'd3;
		end
	end
end

endmodule
