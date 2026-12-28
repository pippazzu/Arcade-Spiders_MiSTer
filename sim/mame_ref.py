#!/usr/bin/env python3
"""
Port of MAME's spiders_discrete sound graph (spiders_a.cpp, with the discrete
nodes from MAME's src/devices/sound/disc_*.hxx) to plain Python, so
that the RTL can be compared with MAME's behaviour without a MAME build.

Each node follows MAME's step() code for the options spiders_a.cpp uses, at
MAME's 48 kHz stream rate. This is the MAME model as it stands, including the
two things that look like slips (see rtl/sound/spiders_sound.v): the web DAC
mask and the LFO gain 57/47 evaluated as 1.

Inputs are taken from the log of the sound board simulation (Vtb_sound):
  "E ecyc ctrl cmd"   voice enables (PIA3 port A), time in E cycles (750 kHz)
  "P ecyc reg value"  PIA4 writes; port B is the web tone preset, port A bits
                      0-2 the web DAC enables

usage: mame_ref.py sound_log.txt out.wav [seconds]
Also writes out.f32 (volts, before the output gain) for compare.py.

Derived from MAME, BSD-3-Clause, copyright Derrick Renaud, Hans Andersson,
K.Wilkins, Couriersud and Frank Palazzolo. The licence text is in
docs/CORES.md.
"""
import math, sys, wave, struct, array

SR = 48000.0
DT = 1.0 / SR
K = 1e3
E_HZ = 750000.0
SOUND_CLK = 6000000.0
TTL = 3.4            # DEFAULT_TTL_V_LOGIC_1


def rc_exp(rc, dt=DT):
    return 1.0 - math.exp(-dt / rc)


class LFSR:
    """DISCRETE_LFSR_NOISE with spiders_lfsr: 17 bits, bit 4 XOR inverted bit
    16 shifted into bit 0, output = inverted bit 16. Amplitude 1, bias 0.5."""
    def __init__(self, clock):
        self.reg = 0
        self.t_clock = 1.0 / clock
        self.t_left = 0.0
        self.out = 1

    def step(self):
        cycles = (self.t_left + DT) / self.t_clock
        n = int(cycles)
        self.t_left = (cycles - n) * self.t_clock
        for _ in range(n):
            f0 = ((self.reg >> 4) & 1) ^ (((self.reg >> 16) & 1) ^ 1)
            self.reg = ((self.reg << 1) | f0) & 0x1ffff
            self.out = ((self.reg >> 16) & 1) ^ 1
        return self.out


class SquareFix:
    def __init__(self, freq):
        self.half = 0.5 / freq
        self.ff = 1
        self.t_left = self.half

    def step(self):
        self.t_left -= DT
        while self.t_left <= 0:
            self.ff ^= 1
            self.t_left += self.half
        return self.ff


class Astable555:
    """dsd_555_astbl, 5 V supply. out_type 'sqw' or 'cap', both with DC.
    cv=None means a free CV pin (2/3 of the supply). r2 = 0 discharges at once."""
    def __init__(self, r1, r2, c, out_type, v_out_high=3.8):
        self.r2 = r2
        self.tc = (r1 + r2) * c
        self.td = r2 * c
        self.ec = rc_exp(self.tc)
        self.ed = rc_exp(self.td) if r2 else 1.0
        self.vcap = 0.0
        self.ff = 1
        self.out_type = out_type
        self.vh = v_out_high
        self.out = 0.0

    def step(self, enable, cv=None):
        if not enable:
            self.out = 0.0
            self.ff = 1
            self.vcap = 0.0
            return self.out
        if cv is None:
            th, tr = 5.0 * 2 / 3, 5.0 / 3
        else:
            if cv < 0.25:
                return self.out
            th, tr = cv, cv / 2.0
        v = self.vcap
        ff = self.ff
        cnt = 0
        if v >= th:
            ff = 0; cnt += 1
        elif v <= tr:
            ff = 1; cnt += 1
        dt = DT
        upd = False
        vch = 5.0
        while True:
            if ff:
                e = rc_exp(self.tc, dt) if upd else self.ec
                vn = v + (vch - v) * e
                dt = 0
                if vn >= th:
                    dt = self.tc * math.log(1.0 / (1.0 - ((vn - th) / (vch - v))))
                    vn = th; ff = 0; cnt += 1; upd = True
            else:
                if self.r2:
                    e = rc_exp(self.td, dt) if upd else self.ed
                    vn = v - v * e
                    dt = 0
                else:
                    vn = tr
                if vn <= tr:
                    if vn < tr and self.r2:
                        dt = self.td * math.log(1.0 / (1.0 - ((tr - vn) / v)))
                    vn = tr; ff = 1; cnt += 1; upd = True
            v = vn
            if not dt:
                break
        self.vcap = v
        if self.out_type == 'cap':
            o = v
        elif cnt >= 2:
            o = 0.0 if self.ff else self.vh
        else:
            o = ff * self.vh
        self.ff = ff
        self.out = o
        return o


class RCDisc5:
    """dst_rcdisc5 with enable = 1: charges at once to in - 0.7 V, discharges
    through R."""
    def __init__(self, r, c):
        self.e = rc_exp(r * c)
        self.v = 0.0

    def step(self, vin):
        u = max(vin - 0.7, 0.0)
        diff = u - self.v
        if diff < 0:
            diff *= self.e
        self.v += diff
        return self.v


class DacR1Cap:
    """dst_dac_r1: one data bit through r, a bias resistor to v_bias, a resistor
    to ground, and a capacitor on the node."""
    def __init__(self, r, v_bias, r_bias, r_gnd, c):
        self.r = r
        self.rt = 1.0 / (1 / r + 1 / r_bias + 1 / r_gnd)
        self.i_bias = v_bias / r_bias
        self.e = rc_exp(self.rt * c)
        self.v = 0.0

    def step(self, bit):
        v = (self.i_bias + (TTL / self.r if bit else 0.0)) * self.rt
        self.v += (v - self.v) * self.e
        return self.v


def web_dac(bits):
    rs = [68 * K, 47 * K, 33 * K, 33 * K]        # R21, R31, R30, R50
    rt = 1.0 / sum(1 / r for r in rs)
    return sum(TTL / rs[b] for b in range(4) if (bits >> b) & 1) * rt


def read_log(path):
    ev = []                                       # (seconds, kind, value)
    cra = crb = 0
    for line in open(path):
        p = line.split()
        if not p:
            continue
        if p[0] == 'E':
            ev.append((int(p[1]) / E_HZ, 'ctrl', int(p[2], 16)))
        elif p[0] == 'P':
            t, reg, val = int(p[1]) / E_HZ, int(p[2]), int(p[3], 16)
            if reg == 1: cra = val
            elif reg == 3: crb = val
            elif reg == 0 and cra & 4: ev.append((t, 'pa', val & 7))
            elif reg == 2 and crb & 4: ev.append((t, 'pb', val))
    ev.sort(key=lambda e: e[0])
    return ev


def run(ev, seconds):
    st = dict(ctrl=0, pa=7, pb=255)      # PIA pins are inputs after reset and read high
    lfsr = LFSR(SOUND_CLK / 1000)
    sq = SquareFix(SOUND_CLK / 1600)
    sq_last = 0
    noise = 0
    note_t_clock = 1.0 / (SOUND_CLK / 21)
    note_t_left = 0.0
    c1 = c2 = 0
    fire_dac = DacR1Cap(10 * K, 5.0, 5 * K, 10 * K, 100e-9)
    fire_env = 0.0
    fire_env_e = rc_exp(2.2 * K * 47e-6)
    fire555 = Astable555(10 * K, 22 * K, 100e-9, 'sqw')
    exp_env = RCDisc5(1000 * K, 0.47e-6)
    swx_dac = DacR1Cap(10 * K, 5.0, (5 * 2.2) / (5 + 2.2) * K, 10 * K, 0.01e-6)
    swx555 = Astable555(10 * K, 22 * K, 22e-9, 'sqw')
    swx_env = RCDisc5(1000 * K, 0.47e-6)
    lfo = Astable555(330 * K, 0, 1e-6, 'cap')
    sw555 = Astable555(100 * K, 330 * K, 0.01e-6, 'cap')
    x555 = Astable555(100 * K, 470 * K, 47e-9, 'cap')

    out = []
    voices = [[] for _ in range(6)]
    ei = 0
    for k in range(int(seconds * SR)):
        t = k * DT
        while ei < len(ev) and ev[ei][0] <= t:
            st[ev[ei][1]] = ev[ei][2]
            ei += 1
        ctrl = st['ctrl']
        fire, expl, swx, sw, x = [(ctrl >> b) & 1 for b in (4, 3, 2, 1, 0)]
        # web tone
        cycles = (note_t_left + DT) / note_t_clock
        inc = int(cycles)
        note_t_left = (cycles - inc) * note_t_clock
        if st['pb'] != 255:
            for _ in range(inc):
                c1 += 1
                if c1 > 255:
                    c1 = st['pb']
                    c2 = (c2 + 1) & 15
        d = st['pa']
        mod = 1 + (d & 4) * 8 + (d & 2) * 4 + (d & 1) * 2
        v_web = web_dac(c2 & mod & 15)
        # noise
        nb = lfsr.step()
        s = sq.step()
        if s and not sq_last:
            noise = nb
        sq_last = s
        # fire
        n40 = fire_dac.step(noise)
        fire_env += (TTL * fire - fire_env) * fire_env_e
        n43 = n40 - fire_env * 2.5 / 24.5
        n44 = fire555.step(1, n43)
        v_fire = n44 if fire else 0.0
        # explosion
        n51 = exp_env.step(TTL * expl)
        v_expl = TTL * noise if n51 > 2.5 else 0.0
        # super-web explosion
        n60 = swx_dac.step(noise)
        n61 = swx555.step(1, n60)
        n63 = swx_env.step(TTL * swx)
        v_swx = n61 if n63 > 2.5 else 0.0
        # super web and X
        n71 = lfo.step(1) * (57 // 47)
        v_sw = sw555.step(sw, n71)
        v_x = x555.step(x, n71)
        vs = (v_web, v_fire, v_expl, v_swx, v_sw, v_x)
        for i in range(6):
            voices[i].append(vs[i])
        out.append(sum(vs))
    return out, voices


def write_wav(path, samples, gain, rate=48000):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(b''.join(struct.pack('<h', max(-32768, min(32767, int(round(s * gain)))))
                               for s in samples))


if __name__ == '__main__':
    log, wav = sys.argv[1], sys.argv[2]
    ev = read_log(log)
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 else max(e[0] for e in ev) + 1.0
    o, voices = run(ev, seconds)
    # remove the mean so that the WAV does not clip on the DC (MAME's output gain is 10000 per volt)
    mean = sum(o) / len(o)
    write_wav(wav, [s - mean for s in o], 4096.0)
    with open(wav.replace('.wav', '.f32'), 'wb') as f:
        array.array('f', o).tofile(f)
    for i, name in enumerate(('web', 'fire', 'expl', 'swx', 'sw', 'x')):
        with open(wav.replace('.wav', '_%s.f32' % name), 'wb') as f:
            array.array('f', voices[i]).tofile(f)
    print('wrote', wav, len(o), 'samples')
