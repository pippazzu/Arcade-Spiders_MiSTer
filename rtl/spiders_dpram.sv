//============================================================================
//  Spiders - dual-port block RAM, one clock, 8 bits wide
//
//  Used for the video/work RAM (CPU on port A, video on port B) and for the
//  ROMs (ROM download on port A, the board on port B).
//  Outputs are registered once: data follows the address by one clock.
//============================================================================

module spiders_dpram #(parameter AW = 14)
(
	input               clk,

	input      [AW-1:0] a_a,
	input         [7:0] d_a,
	input               we_a,
	output reg    [7:0] q_a,

	input      [AW-1:0] a_b,
	input         [7:0] d_b,
	input               we_b,
	output reg    [7:0] q_b
);

reg [7:0] mem[0:(1<<AW)-1];

always @(posedge clk) begin
	if (we_a) begin
		mem[a_a] <= d_a;
		q_a      <= d_a;
	end
	else q_a <= mem[a_a];
end

always @(posedge clk) begin
	if (we_b) begin
		mem[a_b] <= d_b;
		q_b      <= d_b;
	end
	else q_b <= mem[a_b];
end

endmodule
