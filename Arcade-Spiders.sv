//============================================================================
//  Arcade: Spiders (Sigma Enterprises, 1981)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================
//
//  Main board: CPU, PIAs, graphics ROM port and video are in
//  rtl/spiders_main.sv. Sound board: sound CPU, PIA4 and the
//  digital front end are in rtl/spiders_sound_board.sv, the analog voices in
//  rtl/sound/spiders_sound.v.
//
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

///////// Default values for ports not used in this core /////////

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

assign VGA_F1         = 0;
assign VGA_SCALER     = 0;
assign VGA_DISABLE    = 0;
assign HDMI_FREEZE    = 0;
assign HDMI_BLACKOUT  = 0;
assign HDMI_BOB_DEINT = 0;
assign FB_FORCE_BLANK = 0;

assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;
assign LED_USER  = ioctl_download;

//////////////////////////////////////////////////////////////////

// The game is ROT270 (MAME). Unrotated, the visible area is 256 x 224;
// rotated, it is 224 x 256. The original monitor is 4:3 lying on its side, so
// the image is 3:4 when rotated.
wire [1:0] ar = status[122:121];
assign VIDEO_ARX = (!ar) ? (no_rotate ? 12'd4 : 12'd3) : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? (no_rotate ? 12'd3 : 12'd4) : 12'd0;

`include "build_id.v"
localparam CONF_STR = {
	"A.SPIDERS;;",
	"-;",
	"P1,Video;",
	"P1-;",
	"H0P1O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"H0P1O[1],Orientation,Vert,Horz;",
	"P1O[6:4],Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"P1O[7],Flip Screen,Off,On;",
	"P1-;",
	"P1O[13:8],Analog Video H-Pos,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,-32,-31,-30,-29,-28,-27,-26,-25,-24,-23,-22,-21,-20,-19,-18,-17,-16,-15,-14,-13,-12,-11,-10,-9,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1O[18:14],Analog Video V-Pos,0,-1,-2,-3,-4,-5,-6,-7,-8,-9,-10,-11,-12,-13,-14,-15,-16,-17,-18,-19,-20,-21,-22,-23,-24,-25,-26,-27,-28,-29,-30,-31;",
	"P1O[19],Analog H-Sync,Original,Short;",
	"-;",
	"DIP;",
	"-;",
	"T[0],Reset;",
	"R[0],Reset and close OSD;",
	"J1,Fire,Start 1P,Start 2P,Coin,Service;",
	"jn,A,Start,Select,R,L;",
	"V,v",`BUILD_DATE
};

///////////////////////   CLOCKS   ///////////////////////////////

wire clk_sys;      // 44.8 MHz = 4 x 11.2 MHz main-board crystal
wire pll_locked;

pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.locked(pll_locked)
);

///////////////////////   HPS I/O   //////////////////////////////

wire [127:0] status;
wire   [1:0] buttons;
wire         forced_scandoubler;
wire         direct_video;
wire         video_rotated;
wire         new_vmode;

wire         ioctl_download;
wire         ioctl_wr;
wire  [26:0] ioctl_addr;
wire   [7:0] ioctl_dout;
wire  [15:0] ioctl_index;

wire  [15:0] joystick_0, joystick_1;
wire  [21:0] gamma_bus;

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),

	.buttons(buttons),
	.status(status),
	.status_menumask({direct_video}),
	.forced_scandoubler(forced_scandoubler),
	.gamma_bus(gamma_bus),
	.direct_video(direct_video),
	.video_rotated(video_rotated),
	.new_vmode(new_vmode),

	.ioctl_download(ioctl_download),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_index(ioctl_index),
	.ioctl_wait(1'b0),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1)
);

wire reset = RESET | status[0] | buttons[1] | ioctl_download | ~pll_locked;

///////////////////////   ROM DOWNLOAD   /////////////////////////
//
// MRA index 0 delivers the ROMs as one stream (see releases/Spiders.mra):
//   0x0000-0x3FFF  main CPU ROM  (sp-ic74, ic73, ic72, ic71 -> $C000-$FFFF)
//   0x4000-0x47FF  sound CPU ROM (sp-ic3 -> $F800-$FFFF)
//   0x4800-0xB7FF  graphics ROM  (sp-ic33, ic25, ic24, ic23, ic22, ic21, ic20)

wire rom_dl = ioctl_download && (ioctl_index == 16'd0);

wire        rom_main_we  = rom_dl && ioctl_wr && (ioctl_addr[26:14] == 13'd0);
wire        rom_snd_we   = rom_dl && ioctl_wr && (ioctl_addr[26:11] == 16'h0008);
wire        rom_gfx_we   = rom_dl && ioctl_wr && (ioctl_addr >= 27'h4800) && (ioctl_addr < 27'hB800);
wire [13:0] rom_main_a   = ioctl_addr[13:0];
wire [10:0] rom_snd_a    = ioctl_addr[10:0];
wire [14:0] rom_gfx_a    = ioctl_addr[14:0] - 15'h4800;

reg rom_loaded = 1'b0;
always @(posedge clk_sys) begin
	reg old_dl;
	old_dl <= rom_dl;
	if (old_dl & ~rom_dl) rom_loaded <= 1'b1;
end

///////////////////////   DIP SWITCHES   /////////////////////////
//
// MRA index 254: sw[0] = DSW1 ($C060), sw[1] = DSW2 ($C080), sw[2] = DSW3 ($C0A0).

reg [7:0] sw[8];
always @(posedge clk_sys)
	if (ioctl_wr && (ioctl_index == 16'd254) && !ioctl_addr[26:3])
		sw[ioctl_addr[2:0]] <= ioctl_dout;

///////////////////////   INPUTS   ///////////////////////////////
//
// joystick bits: 0 right, 1 left, 2 down, 3 up, 4 fire, 5 start1, 6 start2,
// 7 coin, 8 service.

wire m_right   = joystick_0[0];
wire m_left    = joystick_0[1];
wire m_fire    = joystick_0[4];
wire m_right_2 = joystick_1[0];
wire m_left_2  = joystick_1[1];
wire m_fire_2  = joystick_1[4];
wire m_start1  = joystick_0[5] | joystick_1[5];
wire m_start2  = joystick_0[6] | joystick_1[6];
wire m_coin    = joystick_0[7] | joystick_1[7];
wire m_service = joystick_0[8] | joystick_1[8];

///////////////////////   CORE   /////////////////////////////////

wire ce_11m2, ce_5m6, ce_2m8, ce_2m8_q, ce_700k, ce_6m;

spiders_clocks clocks
(
	.clk_sys(clk_sys),
	.reset(~pll_locked),
	.ce_11m2(ce_11m2),
	.ce_5m6(ce_5m6),
	.ce_2m8(ce_2m8),
	.ce_2m8_q(ce_2m8_q),
	.ce_700k(ce_700k),
	.ce_6m(ce_6m)
);

// The board is held in reset until the ROMs have been downloaded.
reg core_reset = 1'b1;
always @(posedge clk_sys) core_reset <= reset | ~rom_loaded;

// PIA1 port A (IN0) and port B (IN1), active high, as in MAME's spiders driver.
// PA0 is the coin switch: the game applies the coinage DIP switches to it. MAME
// calls it "service coin" and puts the coin on PA1, but PA1 is the PCB's coin
// bypass button, which always adds one credit. PA1 and PA7 (service 2) are not
// mapped.
wire [7:0] in0 = {1'b0, m_start2, m_start1, m_fire_2, m_fire, m_service, 1'b0, m_coin};
wire [3:0] in1 = {m_right, m_left, m_left_2, m_right_2};

wire [2:0] rgb;            // {B,G,R}
wire       hblank, vblank, hsync, vsync;
wire [7:0] snd_ctrl, snd_cmd;   // to the sound board

spiders_main main
(
	.clk_sys(clk_sys),
	.reset(core_reset),

	.ce_pix(ce_5m6),
	.ce_e(ce_2m8),
	.ce_q(ce_2m8_q),
	.ce_char(ce_700k),

	.rom_main_a(rom_main_a),
	.rom_main_we(rom_main_we),
	.rom_gfx_a(rom_gfx_a),
	.rom_gfx_we(rom_gfx_we),
	.rom_d(ioctl_dout),

	.in0(in0),
	.in1(in1),
	.xhatch(1'b0),
	.dsw1(sw[0]),
	.dsw2(sw[1]),
	.dsw3(sw[2]),

	.rgb(rgb),
	.hblank(hblank),
	.vblank(vblank),
	.hsync(hsync),
	.vsync(vsync),

	.snd_ctrl(snd_ctrl),
	.snd_cmd(snd_cmd)
);

///////////////////////   VIDEO OUT   ////////////////////////////

wire no_rotate  = status[1] | direct_video;
wire rotate_ccw = 1'b1;          // ROT270
wire flip       = status[7];

screen_rotate screen_rotate (.*);

// 1 bit per gun on the PCB, expanded to 3:3:3.
wire [8:0] rgb_out = {{3{rgb[0]}}, {3{rgb[1]}}, {3{rgb[2]}}};

// Picture position for CRTs (analog output and direct video).
wire hsync_adj, vsync_adj;

spiders_sync_adjust sync_adjust
(
	.clk_sys(clk_sys),
	.ce_pix(ce_5m6),
	.hpos(status[13:8]),
	.vpos(status[18:14]),
	.short_sync(status[19]),
	.hblank(hblank),
	.hsync_in(hsync),
	.vsync_in(vsync),
	.hsync_out(hsync_adj),
	.vsync_out(vsync_adj)
);

arcade_video #(256, 9) arcade_video
(
	.*,
	.clk_video(clk_sys),
	.ce_pix(ce_5m6),
	.RGB_in(rgb_out),
	.HBlank(hblank),
	.VBlank(vblank),
	.HSync(hsync_adj),
	.VSync(vsync_adj),
	.fx(status[6:4])
);

// Direct Video: have MiSTer read the picture position again when it changes.
spiders_new_vmode vmode
(
	.clk_vid(CLK_VIDEO),
	.enable(direct_video),
	.de(VGA_DE),
	.hs(VGA_HS),
	.vs(VGA_VS),
	.new_vmode(new_vmode)
);

///////////////////////   AUDIO   ////////////////////////////////

wire signed [15:0] audio;

spiders_sound_board sound
(
	.clk_sys(clk_sys),
	.reset(core_reset),

	.ce_6m(ce_6m),
	.ce_model(ce_700k),

	.rom_snd_a(rom_snd_a),
	.rom_snd_we(rom_snd_we),
	.rom_d(ioctl_dout),

	.snd_ctrl(snd_ctrl),
	.snd_cmd(snd_cmd),

	.audio(audio)
);

assign AUDIO_L   = audio;
assign AUDIO_R   = audio;
assign AUDIO_S   = 1'b1;
assign AUDIO_MIX = 2'd0;

endmodule
