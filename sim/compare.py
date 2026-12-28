#!/usr/bin/env python3
"""
Compare the sound board simulation with the MAME reference (mame_ref.py).

usage: compare.py script.txt rtl.wav ref.f32

The reference is in volts with DC; the RTL output is AC coupled, low-pass
filtered and scaled by 4096 counts per volt. The same two filters are applied
to the reference here, so the two can be compared directly.

For every stretch of the script where the voice enables stay the same for at
least 80 ms, prints the RMS level of both, the difference in dB, the strongest
frequency of both and how alike the two spectra are (correlation of the
third-octave band levels, 1.0 = same shape).
"""
import sys, wave
import numpy as np

SR = 48000
GAIN = 4096.0


def load_wav(p):
    w = wave.open(p, 'rb')
    return np.frombuffer(w.readframes(w.getnframes()), dtype='<i2').astype(np.float64) / GAIN


def one_pole(x, fc):
    a = 1.0 - np.exp(-2 * np.pi * fc / SR)
    y = np.empty_like(x)
    s = 0.0
    for i, v in enumerate(x):
        s += (v - s) * a
        y[i] = s
    return y


def output_stage(x):
    x = x - one_pole(x, 1.0 / (2 * np.pi * 100e3 * 100e-9))      # DC block
    fc = 1.0 / (2 * np.pi * 15.9e3 * 1e-9)
    return one_pole(one_pole(x, fc), fc)


def bands(x):
    n = len(x)
    sp = np.abs(np.fft.rfft(x * np.hanning(n))) ** 2
    f = np.fft.rfftfreq(n, 1.0 / SR)
    edges = 50.0 * 2 ** (np.arange(0, 27) / 3.0)
    lv = []
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (f >= lo) & (f < hi)
        lv.append(10 * np.log10(sp[m].sum() + 1e-12) if m.any() else -120.0)
    peak = f[np.argmax(sp[1:]) + 1]
    return np.array(lv), peak


def main():
    script, rtl_p, ref_p = sys.argv[1:4]
    rtl = load_wav(rtl_p)
    ref = output_stage(np.fromfile(ref_p, dtype=np.float32).astype(np.float64))
    n = min(len(rtl), len(ref))
    rtl, ref = rtl[:n], ref[:n]

    ev = []
    for line in open(script):
        p = line.split()
        if len(p) == 3:
            ev.append((float(p[0]) / 1000.0, int(p[1], 16)))
        elif len(p) == 2 and p[1] == 'end':
            ev.append((float(p[0]) / 1000.0, None))
    # merge consecutive events with the same enables
    seg = []
    for t, c in ev:
        if seg and seg[-1][1] == c:
            continue
        seg.append((t, c))

    names = {0x10: 'fire', 0x08: 'explosion', 0x04: 'sw-explosion', 0x02: 'super web', 0x01: 'X', 0x00: '-'}
    print('%9s %9s  %-13s %8s %8s %7s %8s %8s %6s' %
          ('from s', 'to s', 'enables', 'rtl Vrms', 'ref Vrms', 'dB', 'rtl Hz', 'ref Hz', 'shape'))
    for (t0, c), (t1, _) in zip(seg[:-1], seg[1:]):
        if t1 - t0 < 0.08:
            continue
        a, b = int(t0 * SR), min(int(t1 * SR), n)
        if b - a < 2048:
            continue
        x, y = rtl[a:b], ref[a:b]
        rx, ry = np.sqrt(np.mean(x * x)), np.sqrt(np.mean(y * y))
        if rx < 1e-3 and ry < 1e-3:
            continue
        bx, px = bands(x)
        by, py = bands(y)
        m = (bx > bx.max() - 50) | (by > by.max() - 50)
        shape = np.corrcoef(bx[m], by[m])[0, 1] if m.sum() > 2 else float('nan')
        db = 20 * np.log10((rx + 1e-9) / (ry + 1e-9))
        print('%9.3f %9.3f  %-13s %8.4f %8.4f %+7.2f %8.0f %8.0f %6.3f' %
              (t0, t1, names.get(c, '%02x' % c), rx, ry, db, px, py, shape))
    print('whole run: rtl %.4f Vrms, ref %.4f Vrms, rtl peak %.3f V (full scale %.1f V)' %
          (np.sqrt(np.mean(rtl ** 2)), np.sqrt(np.mean(ref ** 2)), np.abs(rtl).max(), 32768 / GAIN))


if __name__ == '__main__':
    main()
