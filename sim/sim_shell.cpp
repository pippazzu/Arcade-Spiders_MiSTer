// Direct Video: does MiSTer know where the picture is after a setting changes?
//
// usage: Vtb_shell <direct video 0|1> <forced scandoubler 0|1> <step> ...
//
// A step is one or more settings, joined by commas: hpos=N vpos=N short=N fx=N
// flip=N aspect=N. "phase=N" sets the clocks into the frame at which
// the change arrives, "for=N" how many frames it is left alone (20).
//
// The game's own position switches are set with the environment variable DSW3
// (hex). The game puts them into the CRTC about 205 frames after it starts.
//
// Main_MiSTer reads the place and the size of the picture (command 0x23) only
// when the count in its first word has moved, and passes them on to a Direct
// Video scaler (video.cpp). This does the same, and compares what MiSTer holds
// with the picture on the VGA pins.
#include "Vtb_shell.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

double sc_time_stamp() { return 0; }
static Vtb_shell *t;
static int dv, bad = 0;

// The picture on the pins, over the last whole frame.
struct Pic { int h, v, samples, lines, uneven, shown; };
static Pic cur, last;
static int hs, vs, de, since_hs, line_len, since_vs, first, samples, frames_seen;
static long long now, frame_start;

static void tick() {
	t->clk = 0; t->eval(); t->clk = 1; t->eval(); now++;
	since_hs++;
	if (hs && !t->hs) { line_len = since_hs; since_hs = 0; since_vs++; }
	if (t->de && !de) { first = since_hs; samples = 0; if (!cur.lines) cur.v = since_vs; }
	if (t->de) samples++;
	if (!t->de && de) {
		if (!cur.lines) { cur.h = first; cur.samples = samples; }
		else if (cur.h != first || cur.samples != samples) cur.uneven++;
		cur.lines++; cur.shown += t->dv_open;
	}
	if (vs && !t->vs) { frame_start = now; frames_seen++; last = cur; cur = Pic(); since_vs = 0; }
	hs = t->hs; vs = t->vs; de = t->de;
}
static void run(long long n) { while (n--) tick(); }
static int word(int w) { t->io_din = w; t->io_strobe = 1; tick(); t->io_strobe = 0; run(3); return t->io_dout; }

static unsigned short status[8];
static void field(int lo, int width, int v) {
	for (int i = 0; i < width; i++) {
		int b = lo + i;
		if (v >> i & 1) status[b / 16] |= 1 << (b % 16); else status[b / 16] &= ~(1 << (b % 16));
	}
}
static void send_status() { t->io_uio = 1; word(0x1e); for (int i = 0; i < 8; i++) word(status[i]); t->io_uio = 0; run(4); }
// A file, as MiSTer sends it: index, start, bytes, end
static void send_file(int index, const unsigned char *d, int n) {
	t->io_fpga = 1; word(0x55); word(index); t->io_fpga = 0; run(4);
	t->io_fpga = 1; word(0x53); word(0xff); t->io_fpga = 0; run(4);
	t->io_fpga = 1; word(0x54); for (int i = 0; i < n; i++) word(d[i]); t->io_fpga = 0; run(4);
	t->io_fpga = 1; word(0x53); word(0); t->io_fpga = 0; run(4);
}

static struct { int count, width, height, rep, h, v; } told = { -1, 0, 0, 0, 0, 0 };
static int reports;
static void poll() {
	int w[19];
	t->io_uio = 1; word(0x23);
	for (int i = 1; i < 19; i++) w[i] = word(0);
	t->io_uio = 0; run(4);
	if (w[1] == told.count) return;
	told = { w[1], w[2], w[4], w[16], w[17], w[18] };
	reports++;
}
// n frames; while there is no picture, the time of n frames
static void frames(int n) {
	while (n--) {
		int f = frames_seen; long long limit = now + 900000;
		while (frames_seen == f && now < limit) tick();
		run(400000); poll();
	}
}
static bool right() {
	// When the sync ends right at the first pixel, video_calc counts from the
	// line before: one line less and one line length more. That is the same place.
	if (told.h == line_len) { told.h = 0; told.v++; }
	return told.width * told.rep == last.samples && told.height == last.lines && told.h == last.h && told.v == last.v;
}

int main(int argc, char **argv) {
	if (argc < 3) return 2;
	dv = atoi(argv[1]);
	t = new Vtb_shell;
	unsigned char dsw[3] = { 0xff, 0x7f, 0x00 };
	if (getenv("DSW3")) dsw[2] = strtol(getenv("DSW3"), 0, 16);
	run(1000);
	t->io_uio = 1; word(0x01); word(dv << 10 | atoi(argv[2]) << 4); t->io_uio = 0; run(4);
	send_status();
	send_file(0, dsw, 0);          // the ROMs are already in place
	send_file(254, dsw, 3);
	frames(25);
	Pic before = last;
	for (int s = 2; s < argc; s++) {
		long long phase = 300000; int wait = 20;
		reports = 0;
		if (s > 2) {
			std::string a = argv[s];
			for (char *p = strtok(&a[0], ","); p; p = strtok(0, ",")) {
				char *q = strchr(p, '='); if (!q) return 2;
				*q++ = 0; int v = atoi(q);
				if      (!strcmp(p, "aspect")) field(121, 2, v);
				else if (!strcmp(p, "fx"))     field(4, 3, v);
				else if (!strcmp(p, "flip"))   field(7, 1, v);
				else if (!strcmp(p, "hpos"))   field(8, 6, v);
				else if (!strcmp(p, "vpos"))   field(14, 5, v);
				else if (!strcmp(p, "short"))  field(19, 1, v);
				else if (!strcmp(p, "phase"))  phase = v;
				else if (!strcmp(p, "for"))    wait = v;
				else return 2;
			}
			int f = frames_seen; while (frames_seen == f) tick();
			run(phase);
			send_status();
			frames(wait);
		}
		bool moved = last.h != before.h || last.v != before.v || last.samples != before.samples || last.lines != before.lines;
		// Without Direct Video nobody uses the place, and a report would only
		// make MiSTer set its own video mode again.
		bool sized = last.samples != before.samples || last.lines != before.lines;
		// A change needs about 16 frames to be reported, and the frame it falls in is uneven.
		bool settled = wait >= 20, ok = last.lines && (!settled || !last.uneven);
		if (s == 2) ok = ok && right();
		else if (dv) ok = ok && (!settled || (right() && reports == (moved ? 1 : 0)));
		else ok = ok && reports == (sized ? 1 : 0);
		bad += !ok;
		printf("  %s %-26s picture %4d x %3d from %4d, %3d; MiSTer holds %4d x %3d from %4d, %3d; %d reports; %d rows in Direct Video\n",
			ok ? "ok  " : "FAIL", s == 2 ? "start" : argv[s], last.samples, last.lines, last.h, last.v,
			told.width * told.rep, told.height, told.h, told.v, reports, last.shown);
		fflush(stdout);
		before = last;
	}
	return bad != 0;
}
