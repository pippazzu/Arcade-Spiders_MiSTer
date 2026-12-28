// Verilator harness for the Spiders sound board.
// usage: Vtb_sound <script> <out.wav>
// Script lines: "time_ms ctrl cmd" (ctrl and cmd in hex) set the main board's
// PIA3 port A (voice enables) and port B (command); "time_ms end" stops.
// The WAV is 48 kHz mono, 16 bit.
#include "Vtb_sound.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

double sc_time_stamp() { return 0; }

struct Ev { double ms; int ctrl; int cmd; };

int main(int argc, char **argv)
{
	Verilated::commandArgs(argc, argv);
	if (argc < 3) { fprintf(stderr, "usage: %s script out.wav\n", argv[0]); return 1; }

	std::vector<Ev> evs;
	double end_ms = 1000;
	FILE *f = fopen(argv[1], "r");
	if (!f) { perror(argv[1]); return 1; }
	char line[256];
	while (fgets(line, sizeof line, f)) {
		double ms; char a[64], b[64];
		int n = sscanf(line, "%lf %63s %63s", &ms, a, b);
		if (n >= 2 && !strcmp(a, "end")) end_ms = ms;
		else if (n == 3) evs.push_back({ms, (int)strtol(a, 0, 16), (int)strtol(b, 0, 16)});
	}
	fclose(f);

	Vtb_sound *t = new Vtb_sound;
	t->snd_ctrl = 0; t->snd_cmd = 0;
	t->clk_reset = 1; t->reset = 1; t->clk = 0;

	const double CLK = 44.8e6;
	long long total = (long long)(end_ms / 1000.0 * CLK);
	std::vector<short> pcm;
	double acc = 0;
	size_t evi = 0;

	for (long long cyc = 0; cyc < total; cyc++) {
		if (cyc == 8)   t->clk_reset = 0;
		if (cyc == 200) t->reset = 0;
		while (evi < evs.size() && evs[evi].ms / 1000.0 * CLK <= cyc) {
			t->snd_ctrl = evs[evi].ctrl; t->snd_cmd = evs[evi].cmd; evi++;
			printf("E %u %02x %02x\n", t->ecyc_o, t->snd_ctrl, t->snd_cmd);
		}
		t->clk = 1; t->eval();
		t->clk = 0; t->eval();
		acc += 48000.0;
		if (acc >= CLK) { acc -= CLK; pcm.push_back((short)t->audio); }
	}
	t->final();

	FILE *w = fopen(argv[2], "wb");
	unsigned n = pcm.size() * 2, sr = 48000, br = 96000;
	unsigned short one = 1, two = 2, bits = 16;
	unsigned riff = 36 + n, fmt = 16;
	fwrite("RIFF", 1, 4, w); fwrite(&riff, 4, 1, w); fwrite("WAVEfmt ", 1, 8, w);
	fwrite(&fmt, 4, 1, w); fwrite(&one, 2, 1, w); fwrite(&one, 2, 1, w);
	fwrite(&sr, 4, 1, w); fwrite(&br, 4, 1, w); fwrite(&two, 2, 1, w); fwrite(&bits, 2, 1, w);
	fwrite("data", 1, 4, w); fwrite(&n, 4, 1, w);
	fwrite(pcm.data(), 2, pcm.size(), w);
	fclose(w);
	delete t;
	return 0;
}
