//============================================================================
//  Spiders - clock enables
//
//  The whole core runs from one 44.8 MHz clock (clk_sys) and uses clock
//  enables for everything else.
//
//  Main board (11.2 MHz crystal):
//    ce_11m2   11.2 MHz   = clk_sys / 4   (master crystal)
//    ce_5m6     5.6 MHz   = clk_sys / 8   (pixel clock)
//    ce_2m8     2.8 MHz   = clk_sys / 16  (falling edge of the 6809 E clock;
//                                          ce_2m8_q is the falling edge of Q,
//                                          a quarter-cycle before it)
//    ce_700k    700 kHz   = clk_sys / 64  (MC6845 character clock)
//
//  Sound board (separate 6 MHz crystal):
//    ce_6m      6 MHz on average, from a fractional accumulator
//               (6 / 44.8 = 15 / 112). Jitter is one clk_sys period (22 ns),
//               which doesn't matter for audio.
//============================================================================

module spiders_clocks
(
	input      clk_sys,     // 44.8 MHz
	input      reset,

	output reg ce_11m2,
	output reg ce_5m6,
	output reg ce_2m8,
	output reg ce_2m8_q,
	output reg ce_700k,
	output reg ce_6m
);

reg [5:0] div;
always @(posedge clk_sys) begin
	if (reset) div <= 6'd0;
	else       div <= div + 6'd1;

	ce_11m2  <= (div[1:0] == 2'd3);
	ce_5m6   <= (div[2:0] == 3'd7);
	ce_2m8   <= (div[3:0] == 4'd15);
	ce_2m8_q <= (div[3:0] == 4'd11);
	ce_700k  <= (div[5:0] == 6'd63);
end

// 6 MHz sound-board clock: add 15 each clk_sys and wrap at 112.
reg [6:0] acc6;
always @(posedge clk_sys) begin
	if (reset) begin
		acc6  <= 7'd0;
		ce_6m <= 1'b0;
	end
	else if (acc6 >= 7'd97) begin   // 97 + 15 = 112
		acc6  <= acc6 - 7'd97;
		ce_6m <= 1'b1;
	end
	else begin
		acc6  <= acc6 + 7'd15;
		ce_6m <= 1'b0;
	end
end

endmodule
