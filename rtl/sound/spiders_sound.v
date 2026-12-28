// ---------------------------------------------------------------------------
// spiders_sound - circuit model of the analog half of the Spiders sound board
// (A-42). The board is Galaxian's sound section with a CPU added, and this
// model is built from the same blocks as the Galaxian model (snd_*.v).
//
// Every capacitor is a state variable that is updated FS times a second from
// the resistors around it. Constants are computed from the parts list below
// when the design is compiled. See snd_kcoef.vh for the number format
// (1 V = 65536).
//
// WHERE THE VALUES COME FROM
//
// The available schematic is mostly unreadable. MAME's
// spiders_a.cpp (Hans Andersson, from Don Maeby's redrawn schematic) gives the
// structure and most part values, but its own comments say it is incomplete
// ("To Do: add filters", no mixer). A recording of a real cabinet (address and
// measurements in docs/HARDWARE.md) settles much of the rest.
//
//   MAME = 0 (default)  The circuit corrected to match the recording:
//     web tone      QA always on, PA0/PA1 switch QB/QC, QD never heard.
//                   Two high-pass poles stand in for C7 and the IC8 stage.
//     fire          Galaxian's FIRE circuit: 3 kHz gliding down, fading over
//                   about 0.3 s. (MAME: 360 Hz, stops with the enable.)
//     explosion     fades with the envelope voltage instead of being cut off
//                   at a threshold, and goes through a band-pass at 1.1 kHz.
//     super-web     fades the same way.
//     explosion
//     super web, X  square outputs of IC14, CV buffer gain 57/47 and clipped
//                   at 3.7 V (the LM324 cannot go higher on a 5 V supply).
//     mixer         weights set to the levels in the recording.
//   MAME = 1            As MAME, node by node, for checking against it.
//
// Values marked MEASURED come from the recording and are equivalents, not
// parts read from the board. X was not found in the recording; it is assumed
// to work like super web, the other half of the same chip.
//
// Not on the board, in both modes: a DC-blocking stage and two anti-alias
// poles before the 16-bit output.
//
// TIMING RULE
//
// Every register in this module and in the snd_* blocks changes only on ce
// (one clk in CE_DIV), and every input is registered on ce before use. The
// arithmetic between two registers therefore has CE_DIV clock periods to
// settle, and Arcade-Spiders.sdc declares these paths multicycle. Keep the
// rule when changing this file: no register here may update without ce.
// ---------------------------------------------------------------------------
module spiders_sound #(
	parameter integer CLK_HZ        = 44800000,
	parameter integer CE_DIV        = 64,       // model rate = CLK_HZ / CE_DIV
	parameter integer OUT_GAIN      = 4096,     // output counts per volt
	parameter         MAME          = 0         // 1 = do exactly as MAME
) (
	input             clk,
	input             rst,
	input             ce,            // one model step, one clk wide, every CE_DIV clocks

	input       [3:0] web_q,         // web tone counter, IC11b QA-QD
	input       [2:0] web_en,        // PIA4 PA0-PA2; PA0 and PA1 switch QB and QC
	input             noise,         // sampled noise (IC18b)

	input             fire_en,       // PIA3 PA4
	input             expl_en,       // PIA3 PA3
	input             swexpl_en,     // PIA3 PA2
	input             sweb_en,       // PIA3 PA1
	input             x_en,          // PIA3 PA0

	output reg signed [15:0] snd_out = 16'sd0
);
`include "snd_kcoef.vh"

localparam integer FS = CLK_HZ / CE_DIV;   // model updates per second
localparam integer W  = 24;                // width of a voltage signal
localparam integer E  = 24;                // extra fraction bits inside the integrators

// =========================================================== parts list
// Resistors in ohms (designators as in MAME's spiders_a.cpp)
localparam integer R21 = 68000, R31 = 47000, R30 = 33000, R50 = 33000;  // web DAC: QA, QB, QC, QD
localparam integer R29 = 10000;                  // noise into the fire 555 CV
localparam integer R11 = 2200;                   // fire CV envelope
localparam integer R10 = 10000,  R18 = 22000;    // IC10 fire 555
localparam integer R51 = 1000000;                // explosion envelope discharge
localparam integer R44 = 10000,  R49 = 2200;     // super-web explosion CV network
localparam integer R48 = 10000,  R47 = 22000;    // IC16b super-web explosion 555
localparam integer R9  = 1000000;                // super-web explosion envelope discharge
localparam integer R46 = 330000;                 // IC16a LFO
localparam integer R27 = 10000,  R28 = 47000;    // LM324 buffer, gain 1 + R27/R28
localparam integer R22 = 100000, R33 = 330000;   // IC14a super web
localparam integer R23 = 100000, R32 = 470000;   // IC14b X
localparam integer R555_UP = 5000, R555_DN = 10000;   // inside every 555: CV pin to VCC and to ground
localparam integer R_ENV_CHG = 100;              // envelope charge path (diode + driver), MAME: instant

// MEASURED: fire is Galaxian's circuit, with Galaxian's values (R41, R44-R48)
localparam integer RF_ENV = 100000;              // envelope discharge
localparam integer RF_NOISE = 10000;             // noise into the CV pin
localparam integer RF_CHG = 2200, RF_CV = 2200;  // enable to C11, C11 to the CV pin
localparam integer R555_CV = 3333;               // the 5k/10k divider at a CV pin, as one resistor

// MEASURED: envelope discharge, from the fade of each voice
localparam integer R_EXPL_DIS = 190000;          //  96 dB/s with C8
localparam integer R_SWX_DIS  = 555000;          //  33 dB/s with C9

// MEASURED: explosion band-pass, 1.1 kHz. Resistors and Q are Galaxian's HIT
// filter (R35-R39); the capacitors are scaled to put the peak in place.
localparam integer BP_R1 = 150000, BP_R2 = 22000, BP_R3 = 470000;
localparam integer BP_RA = 33000,  BP_RB = 22000;       // bias divider, 2 V
localparam integer BP_C1 = 1500,   BP_C2 = 1500;

// Capacitors in picofarads (1 uF = 1,000,000 pF)
localparam integer C100 = 100000;                // fire 555 CV pin, 0.1 uF
localparam integer C11  = 47000000;              // fire CV envelope, 47 uF
localparam integer C12  = 100000;                // IC10 timing, 0.1 uF
localparam integer C8   = 470000;                // explosion envelope, 0.47 uF
localparam integer C25  = 10000;                 // super-web explosion CV pin, 0.01 uF
localparam integer C24  = 22000;                 // IC16b timing, 0.022 uF
localparam integer C9   = 470000;                // super-web explosion envelope, 0.47 uF
localparam integer C23  = 1000000;               // IC16a LFO, 1 uF
localparam integer C16  = 10000;                 // IC14a timing, 0.01 uF
localparam integer C15  = 47000;                 // IC14b timing, 0.047 uF
localparam integer CF_T = 10000, CF_CV = 10000;  // MEASURED: fire 555 timing and CV pin, 0.01 uF
localparam integer CF_ENV = 1000000;             // MEASURED: fire envelope, 1 uF
localparam integer C7   = 10000;                 // web tone coupling, 0.01 uF
localparam integer R_WEB_HP = 20000;             // MEASURED: 800 Hz with C7

// Mixer weights, 65536 = 1. MEASURED: levels in the recording, +/- 3 dB. Every
// voice is matched as heard there. The cabinet and the recording lose treble,
// but no voice is corrected for that: doing it for fire alone makes the shots
// far too loud.
localparam [17:0] MIX_WEB  = 18'd41300;
localparam [17:0] MIX_FIRE = 18'd12203;
localparam [17:0] MIX_EXPL = 18'd17236;
localparam [17:0] MIX_SWX  = 18'd65536;
localparam [17:0] MIX_VCO  = 18'd13107;

// ============================================================ voltages
localparam integer V_CC      = 5 * SND_ONE_V;    // 5 V supply
localparam integer V_TTL     = 222822;           // 3.4 V: TTL output high (MAME DEFAULT_TTL_V_LOGIC_1)
localparam integer V_555_HI  = 249037;           // 3.8 V: 555 output high (MAME: supply - 1.2 V)
localparam integer V_DIODE   = 45875;            // 0.7 V diode drop
localparam integer V_4066_ON = 163840;           // 2.5 V: a 4066 conducts above this control voltage
localparam integer V_555_TH  = (2 * V_CC) / 3;   // free CV pin
localparam integer V_555_TR  = V_CC / 3;
localparam integer V_OPAMP_MAX = 229376;         // 3.5 V: highest LM324 output on 5 V (band-pass)
localparam integer V_BUF_MAX   = 242483;         // MEASURED: 3.7 V, where the LFO buffer clips

// ========================================================= conductances
localparam [63:0] G21 = snd_g(R21), G31 = snd_g(R31), G30 = snd_g(R30), G50 = snd_g(R50);
localparam [63:0] G29 = snd_g(R29), G44 = snd_g(R44), G49 = snd_g(R49);
localparam [63:0] G555_UP = snd_g(R555_UP), G555_DN = snd_g(R555_DN);

// ======================================================= input sampling
// (see TIMING RULE above)
reg [3:0] web_q_r = 0;
reg [2:0] web_en_r = 0;
reg       noise_r = 0, fire_r = 0, expl_r = 0, swexpl_r = 0, sweb_r = 0, x_r = 0;

always @(posedge clk) begin
	if (ce) begin
		web_q_r  <= web_q;
		web_en_r <= web_en;
		noise_r  <= noise;
		fire_r   <= fire_en;
		expl_r   <= expl_en;
		swexpl_r <= swexpl_en;
		sweb_r   <= sweb_en;
		x_r      <= x_en;
	end
end

// ============================================================ WEB TONE
// Four resistors from the counter outputs meet in one node (MAME: DAC_R1,
// no load): by Millman, V = sum of (3.4 V * G) over the bits that are high,
// divided by the sum of all four G. A bit whose 4066 is off is treated as low,
// as MAME does.
function integer web_dac_volts;
	input [3:0] bits;
	reg [63:0] i_sum;
	begin
		i_sum = 0;
		if (bits[0]) i_sum = i_sum + G21 * V_TTL;
		if (bits[1]) i_sum = i_sum + G31 * V_TTL;
		if (bits[2]) i_sum = i_sum + G30 * V_TTL;
		if (bits[3]) i_sum = i_sum + G50 * V_TTL;
		web_dac_volts = snd_div(i_sum, G21 + G31 + G30 + G50);
	end
endfunction

wire signed [W-1:0] web_dac_table [0:15];
genvar n;
generate
	for (n = 0; n < 16; n = n + 1) begin : g_web_dac
		localparam integer V = web_dac_volts(n);
		assign web_dac_table[n] = V;
	end
endgenerate

wire [3:0] web_mask = MAME ? {web_en_r[1], 1'b0, web_en_r[0], 1'b1}
                           : {1'b0, web_en_r[1], web_en_r[0], 1'b1};
wire signed [W-1:0] v_web_dac = web_dac_table[web_q_r & web_mask];

wire signed [W-1:0] v_web;
generate
	if (MAME) begin : g_web_mame
		assign v_web = v_web_dac;
	end
	else begin : g_web
		wire signed [W-1:0] lp1, lp2;
		wire signed [W-1:0] hp1 = v_web_dac - lp1;
		snd_rc #(.FS(FS), .R(R_WEB_HP), .C_PF(C7), .W(W), .E(E)) u_hp1 (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_web_dac), .y(lp1));
		snd_rc #(.FS(FS), .R(R_WEB_HP), .C_PF(C7), .W(W), .E(E)) u_hp2 (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(hp1), .y(lp2));
		assign v_web = hp1 - lp2;
	end
endgenerate

// ================================================================ FIRE
wire signed [W-1:0] v_fire;
generate
	if (MAME) begin : g_fire_mame
		// IC10 555. Its CV pin is fed by the sampled noise through R29 and by the
		// 555's internal divider, with C100 to ground.
		localparam [63:0]  G_FIRE_CV        = G29 + G555_UP + G555_DN;
		localparam integer FIRE_CV_NOISE_HI = snd_div(V_TTL * G29 + V_CC * G555_UP, G_FIRE_CV);
		localparam integer FIRE_CV_NOISE_LO = snd_div(V_CC * G555_UP, G_FIRE_CV);

		wire signed [W-1:0] v_fire_cv_target = noise_r ? FIRE_CV_NOISE_HI : FIRE_CV_NOISE_LO;
		wire signed [W-1:0] v_fire_dac;
		snd_rc #(.FS(FS), .TAU_PS(snd_tau_cg(C100, G_FIRE_CV)), .W(W), .E(E), .INIT(FIRE_CV_NOISE_LO)) u_c100 (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_fire_cv_target), .y(v_fire_dac));

		// Envelope on R11/C11: while FIRE is on it rises toward 3.4 V and pulls the
		// CV down, so the pitch climbs during the shot. MAME: CV = dac - env * 2.5/24.5.
		wire signed [W-1:0] v_fire_env_target = fire_r ? V_TTL : 0;
		wire signed [W-1:0] v_fire_env;
		snd_rc #(.FS(FS), .R(R11), .C_PF(C11), .W(W), .E(E)) u_c11 (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_fire_env_target), .y(v_fire_env));

		localparam [17:0] FIRE_ENV_SHARE = snd_frac(2500, 24500);
		wire signed [W-1:0] v_fire_cv = v_fire_dac - snd_scale(v_fire_env, FIRE_ENV_SHARE);

		wire fire_q;
		snd_555_astable #(.FS(FS), .R1(R10), .R2(R18), .C_PF(C12), .VCC(V_CC), .W(W), .E(E)) u_ic10 (
			.clk(clk), .rst(rst), .ce(ce), .en(1'b1), .cv(v_fire_cv), .vcap(), .q(fire_q));

		// 4066: the square wave passes while FIRE is on.
		assign v_fire = (fire_r & fire_q) ? V_555_HI : 0;
	end
	else begin : g_fire
		// Galaxian's FIRE. C11 charges through RF_CHG while the enable is off
		// and pulls the CV pin up through RF_CV (low pitch); a shot discharges
		// it a little, so the pitch jumps up and then glides back down.
		localparam [63:0]  G_CV_SIDE  = snd_g(RF_NOISE) + snd_g(R555_CV);
		localparam integer R_CV_SIDE  = snd_div(64'd1000000000, G_CV_SIDE);
		localparam [63:0]  G_C11_CV   = snd_g(RF_CV + R_CV_SIDE);
		localparam [63:0]  G_C11      = snd_g(RF_CHG) + G_C11_CV;
		localparam [63:0]  G_CV       = snd_g(RF_NOISE) + snd_g(RF_CV) + snd_g(R555_CV);
		localparam integer SIDE_HI    = snd_div(V_TTL * snd_g(RF_NOISE) + V_555_TH * snd_g(R555_CV), G_CV_SIDE);
		localparam integer SIDE_LO    = snd_div(V_555_TH * snd_g(R555_CV), G_CV_SIDE);
		localparam integer C11_OFF_HI = snd_div(V_TTL * snd_g(RF_CHG) + SIDE_HI * G_C11_CV, G_C11);
		localparam integer C11_OFF_LO = snd_div(V_TTL * snd_g(RF_CHG) + SIDE_LO * G_C11_CV, G_C11);
		localparam integer C11_ON_HI  = snd_div(SIDE_HI * G_C11_CV, G_C11);
		localparam integer C11_ON_LO  = snd_div(SIDE_LO * G_C11_CV, G_C11);
		localparam integer CV_HI      = snd_div(V_TTL * snd_g(RF_NOISE) + V_555_TH * snd_g(R555_CV), G_CV);
		localparam integer CV_LO      = snd_div(V_555_TH * snd_g(R555_CV), G_CV);
		localparam [17:0]  CV_SHARE   = snd_frac(snd_g(RF_CV), G_CV);

		wire signed [W-1:0] v_c11_target = fire_r ? (noise_r ? C11_ON_HI  : C11_ON_LO)
		                                          : (noise_r ? C11_OFF_HI : C11_OFF_LO);
		wire signed [W-1:0] v_c11, v_cv, v_env;
		snd_rc #(.FS(FS), .TAU_PS(snd_tau_cg(C11, G_C11)), .W(W), .E(E), .INIT(C11_OFF_LO)) u_c11 (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_c11_target), .y(v_c11));

		wire signed [W-1:0] v_cv_target = snd_scale(v_c11, CV_SHARE) + (noise_r ? CV_HI : CV_LO);
		snd_rc #(.FS(FS), .TAU_PS(snd_tau_cg(CF_CV, G_CV)), .W(W), .E(E), .INIT(V_555_TH)) u_cv (
			.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_cv_target), .y(v_cv));

		wire q;
		snd_555_astable #(.FS(FS), .R1(R10), .R2(R18), .C_PF(CF_T), .VCC(V_CC), .W(W), .E(E)) u_ic10 (
			.clk(clk), .rst(rst), .ce(ce), .en(1'b1), .cv(v_cv), .vcap(), .q(q));

		// The 555 switches the envelope voltage through a 4066, and only then
		// does the envelope discharge.
		snd_diode_rc #(.FS(FS), .R_CHG(R_ENV_CHG), .R_DIS(RF_ENV), .C_PF(CF_ENV), .VD(V_DIODE), .W(W), .E(E)) u_env (
			.clk(clk), .rst(rst), .ce(ce), .dis(q), .vin(fire_r ? V_TTL : 0), .vc(v_env));
		assign v_fire = q ? v_env : 0;
	end
endgenerate

// =========================================================== EXPLOSION
// The enable charges C8 through a diode; it discharges when the enable drops.
// A 4066 lets it through as noise. MAME passes full-level noise while C8 is
// above the 4066 threshold; on the real board the noise fades with C8.
wire signed [W-1:0] v_expl_env;
snd_diode_rc #(.FS(FS), .R_CHG(R_ENV_CHG), .R_DIS(MAME ? R51 : R_EXPL_DIS), .C_PF(C8), .VD(V_DIODE), .W(W), .E(E)) u_c8 (
	.clk(clk), .rst(rst), .ce(ce), .dis(1'b1), .vin(expl_r ? V_TTL : 0), .vc(v_expl_env));

wire signed [W-1:0] v_expl;
generate
	if (MAME) begin : g_expl_mame
		assign v_expl = ((v_expl_env > V_4066_ON) & noise_r) ? V_TTL : 0;
	end
	else begin : g_expl
		localparam integer V_BP_BIAS = snd_div(64'd1 * V_CC * BP_RB, BP_RA + BP_RB);
		snd_mfb_bandpass #(.FS(FS), .R1(BP_R1), .R2(BP_R2), .R3(BP_R3), .C1_PF(BP_C1), .C2_PF(BP_C2),
		                   .VREF(V_BP_BIAS), .VMIN(0), .VMAX(V_OPAMP_MAX), .W(W), .E(E)) u_bp (
			.clk(clk), .rst(rst), .ce(ce), .sw(1'b1), .vin(noise_r ? v_expl_env : 0), .vo(v_expl));
	end
endgenerate

// ================================================= SUPER-WEB EXPLOSION
// IC16b 555. CV pin: noise through R44, the internal divider, and R49 to VCC
// in parallel with the internal 5k; C25 to ground.
localparam [63:0]  G_SWX_UP        = G555_UP + G49;
localparam [63:0]  G_SWX_CV        = G44 + G_SWX_UP + G555_DN;
localparam integer SWX_CV_NOISE_HI = snd_div(V_TTL * G44 + V_CC * G_SWX_UP, G_SWX_CV);
localparam integer SWX_CV_NOISE_LO = snd_div(V_CC * G_SWX_UP, G_SWX_CV);

wire signed [W-1:0] v_swx_cv_target = noise_r ? SWX_CV_NOISE_HI : SWX_CV_NOISE_LO;
wire signed [W-1:0] v_swx_cv;
snd_rc #(.FS(FS), .TAU_PS(snd_tau_cg(C25, G_SWX_CV)), .W(W), .E(E), .INIT(SWX_CV_NOISE_LO)) u_c25 (
	.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_swx_cv_target), .y(v_swx_cv));

wire swx_q;
snd_555_astable #(.FS(FS), .R1(R48), .R2(R47), .C_PF(C24), .VCC(V_CC), .W(W), .E(E)) u_ic16b (
	.clk(clk), .rst(rst), .ce(ce), .en(1'b1), .cv(v_swx_cv), .vcap(), .q(swx_q));

wire signed [W-1:0] v_swx_env;
snd_diode_rc #(.FS(FS), .R_CHG(R_ENV_CHG), .R_DIS(MAME ? R9 : R_SWX_DIS), .C_PF(C9), .VD(V_DIODE), .W(W), .E(E)) u_c9 (
	.clk(clk), .rst(rst), .ce(ce), .dis(1'b1), .vin(swexpl_r ? V_TTL : 0), .vc(v_swx_env));

wire signed [W-1:0] v_swx = !swx_q ? 0 :
                            !MAME  ? v_swx_env :
                            (v_swx_env > V_4066_ON) ? V_555_HI : 0;

// ================================================================= LFO
// IC16a 555, free running: C23 charges through R46 from 1/3 to 2/3 of the
// supply and is then discharged at once (no resistor in the discharge path),
// a 4.4 Hz sawtooth. The capacitor voltage is the output.
reg  signed [W+E-1:0] lfo_acc = 0;
wire signed [W-1:0]   v_lfo = lfo_acc[W+E-1:E];
wire signed [W:0]     lfo_d = V_CC - v_lfo;
wire signed [W+E:0]   lfo_inc;

snd_kmul #(.FS(FS), .TAU_PS(64'd1 * R46 * C23), .DW(W+1), .E(E)) u_lfo_k (.d(lfo_d), .inc(lfo_inc));

always @(posedge clk) begin
	if (rst)
		lfo_acc <= 0;
	else if (ce) begin
		if (v_lfo >= V_555_TH)
			lfo_acc <= V_555_TR * (64'sd1 << E);
		else
			lfo_acc <= lfo_acc + lfo_inc[W+E-1:0];
	end
end

// LM324 buffer into the CV pins of both halves of IC14. MAME writes the gain
// 57/47 in C, where it evaluates to 1.
localparam [17:0] LFO_GAIN = MAME ? SND_ONE_V : SND_ONE_V + snd_div(64'd1 * SND_ONE_V * R27, R28);

reg signed [W-1:0] v_vco_cv = 0;
wire signed [W-1:0] v_buf = snd_scale(v_lfo, LFO_GAIN);
always @(posedge clk) if (ce) v_vco_cv <= (!MAME && v_buf > V_BUF_MAX) ? V_BUF_MAX : v_buf;

// ====================================================== SUPER WEB and X
// IC14a and IC14b: the enable is the 555 RESET pin. The mixer gets the
// square outputs (MAME: the capacitor voltages); 0 V while off.
wire signed [W-1:0] v_sweb_cap, v_x_cap;
wire                sweb_q, x_q;

snd_555_astable #(.FS(FS), .R1(R22), .R2(R33), .C_PF(C16), .VCC(V_CC), .W(W), .E(E)) u_ic14a (
	.clk(clk), .rst(rst), .ce(ce), .en(sweb_r), .cv(v_vco_cv), .vcap(v_sweb_cap), .q(sweb_q));
snd_555_astable #(.FS(FS), .R1(R23), .R2(R32), .C_PF(C15), .VCC(V_CC), .W(W), .E(E)) u_ic14b (
	.clk(clk), .rst(rst), .ce(ce), .en(x_r), .cv(v_vco_cv), .vcap(v_x_cap), .q(x_q));

wire signed [W-1:0] v_sweb = !sweb_r    ? 0 :
                             MAME       ? v_sweb_cap : (sweb_q ? V_555_HI : 0);
wire signed [W-1:0] v_x    = !x_r       ? 0 :
                             MAME       ? v_x_cap : (x_q ? V_555_HI : 0);

// =============================================================== MIXER
// MAME: plain sum of the six voices. Otherwise weighted.
wire signed [W-1:0] v_sum_mame = v_web + v_fire + v_expl + v_swx + v_sweb + v_x;
wire signed [W-1:0] v_vco      = v_sweb + v_x;
wire signed [W-1:0] v_sum      = snd_scale(v_web,  MIX_WEB)  + snd_scale(v_fire, MIX_FIRE)
                               + snd_scale(v_expl, MIX_EXPL) + snd_scale(v_swx,  MIX_SWX)
                               + snd_scale(v_vco,  MIX_VCO);
reg signed [W-1:0] v_mix = 0;
always @(posedge clk) begin
	if (rst)     v_mix <= 0;
	else if (ce) v_mix <= MAME ? v_sum_mame : v_sum;
end

// ============================================================== OUTPUT
// Not in MAME's model: DC block (16 Hz, standing in for the board's coupling
// capacitors) and two 10 kHz low-pass poles against aliasing at the 48 kHz
// audio output.
wire signed [W-1:0] v_dc;
snd_rc #(.FS(FS), .R(100000), .C_PF(100000), .W(W), .E(E)) u_dc (
	.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_mix), .y(v_dc));
wire signed [W-1:0] v_ac = v_mix - v_dc;

wire signed [W-1:0] v_aa1, v_aa2;
snd_rc #(.FS(FS), .R(15900), .C_PF(1000), .W(W), .E(E)) u_aa1 (
	.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_ac), .y(v_aa1));
snd_rc #(.FS(FS), .R(15900), .C_PF(1000), .W(W), .E(E)) u_aa2 (
	.clk(clk), .rst(rst), .ce(ce), .hold(1'b0), .x(v_aa1), .y(v_aa2));

wire signed [31:0] out_scaled = snd_scale(v_aa2, OUT_GAIN);

// Silent for 65535 steps (~94 ms) after reset while the DC block settles.
reg [15:0] mute = 16'hffff;
always @(posedge clk) begin
	if (rst)
		mute <= 16'hffff;
	else if (ce && mute != 0)
		mute <= mute - 1'd1;
	if (ce)
		snd_out <= (mute != 0)           ? 16'sd0 :
		           (out_scaled > 32767)  ? 16'sd32767 :
		           (out_scaled < -32768) ? 16'sh8000   :
		                                   out_scaled[15:0];
end

endmodule
