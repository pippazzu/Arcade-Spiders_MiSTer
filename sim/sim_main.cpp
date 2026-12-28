// Verilator harness for the Spiders main board.
// usage: Vtb_main <frames> [first_dump_frame] [dump_every] [script]
// Writes out/frame_NNNN.ppm: the whole raster, blanking shown dark blue-grey,
// and out/snd_script.txt: every change of the two sound ports (PIA3 A and B)
// as "time_ms ctrl cmd", the input format of the sound board simulation.
#include "Vtb_main.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

static const int W = 400, H = 300;

double sc_time_stamp() { return 0; }

struct Ev { int frame; int in0; int in1; };

int main(int argc, char **argv)
{
	Verilated::commandArgs(argc, argv);
	int frames = argc > 1 ? atoi(argv[1]) : 60;
	int first  = argc > 2 ? atoi(argv[2]) : 0;
	int every  = argc > 3 ? atoi(argv[3]) : 10;

	// optional input script: lines of "frame in0hex in1hex"
	std::vector<Ev> evs;
	if (argc > 4) {
		FILE *f = fopen(argv[4], "r");
		if (f) { Ev e; while (fscanf(f, "%d %x %x", &e.frame, &e.in0, &e.in1) == 3) evs.push_back(e); fclose(f); }
	}
	size_t evi = 0;

	Vtb_main *t = new Vtb_main;
	t->in0 = 0; t->in1 = 0;
	t->dsw1 = 0xFF; t->dsw2 = 0x7F; t->dsw3 = 0x00;
	if (getenv("DSW1")) t->dsw1 = strtol(getenv("DSW1"), 0, 16);
	if (getenv("DSW2")) t->dsw2 = strtol(getenv("DSW2"), 0, 16);
	if (getenv("DSW3")) t->dsw3 = strtol(getenv("DSW3"), 0, 16);
	t->clk_reset = 1; t->reset = 1; t->clk = 0;

	std::vector<unsigned char> img(W * H * 3, 0);
	int x = 0, y = 0, frame = 0;
	int ohs = 0, ovs = 0;
	long long cyc = 0;
	int act_w = 0, act_h = 0, line_act = 0, lines = 0, pix_in_line = 0, line_len = 0;
	long long nonblack = 0;
	long long frame_start_cyc = 0;
	int irqs = 0, firqs = 0, oirq = 1, ofirq = 1;
	FILE *ss = fopen("out/snd_script.txt", "w");
	int octrl = 0, ocmd = 0;

	while (frame < frames && !Verilated::gotFinish()) {
		if (cyc == 8)   t->clk_reset = 0;
		if (cyc == 200) t->reset = 0;

		int cepix = t->ce_pix;
		t->clk = 1; t->eval();
		t->clk = 0; t->eval();
		cyc++;

		if (ss && !t->reset && (t->snd_ctrl != octrl || t->snd_cmd != ocmd)) {
			octrl = t->snd_ctrl; ocmd = t->snd_cmd;
			fprintf(ss, "%.4f %02x %02x\n", cyc / 44800.0, octrl, ocmd);
		}
		if (oirq && !t->irq_n) irqs++;
		if (ofirq && !t->firq_n) firqs++;
		oirq = t->irq_n; ofirq = t->firq_n;

		if (!cepix) continue;

		int hs = t->hsync, vs = t->vsync;
		if (hs && !ohs) {
			if (line_act) { act_h++; if (line_act > act_w) act_w = line_act; }
			line_len = pix_in_line; pix_in_line = 0;
			line_act = 0; x = 0; y++; lines++;
		}
		if (vs && !ovs) {
			if (frame >= first && ((frame - first) % every) == 0) {
				char fn[64]; snprintf(fn, sizeof fn, "out/frame_%04d.ppm", frame);
				FILE *f = fopen(fn, "wb");
				fprintf(f, "P6\n%d %d\n255\n", W, H);
				fwrite(img.data(), 1, img.size(), f); fclose(f);
			}
			printf("frame %4d: %lld clk (%.3f Hz), %d lines x %d px, active %d x %d, nonblack %lld, pc %04x, irq %d firq %d flip %d\n",
				frame, cyc - frame_start_cyc, 44.8e6 / (double)(cyc - frame_start_cyc), lines, line_len,
				act_w, act_h, nonblack, t->pc, irqs, firqs, t->flip);
			fflush(stdout);
			frame_start_cyc = cyc;
			std::fill(img.begin(), img.end(), 0);
			y = 0; lines = 0; act_w = 0; act_h = 0; nonblack = 0; irqs = 0; firqs = 0;
			frame++;
			while (evi < evs.size() && evs[evi].frame <= frame) { t->in0 = evs[evi].in0; t->in1 = evs[evi].in1; evi++; }
		}
		ohs = hs; ovs = vs;

		bool blank = t->hblank || t->vblank;
		if (!blank) { line_act++; if (t->rgb) nonblack++; }
		if (x < W && y < H) {
			unsigned char *p = &img[(y * W + x) * 3];
			if (blank) { p[0] = hs ? 60 : 20; p[1] = vs ? 60 : 20; p[2] = 40; }
			else { p[0] = (t->rgb & 1) ? 255 : 0; p[1] = (t->rgb & 2) ? 255 : 0; p[2] = (t->rgb & 4) ? 255 : 0; }
		}
		x++; pix_in_line++;

		// no sync at all: bail out with a status line every 0.25 s
		if (cyc - frame_start_cyc > 44800000 / 4) {
			printf("no vsync for 0.25 s: pc %04x\n", t->pc); fflush(stdout);
			frame_start_cyc = cyc; frame++;
		}
	}
	if (ss) { fprintf(ss, "%.1f end\n", cyc / 44800.0); fclose(ss); }
	t->final();
	delete t;
	return 0;
}
