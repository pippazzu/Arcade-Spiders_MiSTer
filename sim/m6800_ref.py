#!/usr/bin/env python3
"""
Reference model of the Spiders sound CPU: an MC6800 interpreter with the
cycle counts from the Motorola data sheet, the 6802's 128 bytes of RAM, the
ROM at $F800 and a minimal PIA4 at $0080.

It is independent of the RTL. Fed the same commands at the same E cycles, its
PIA4 writes should match the RTL simulation's in value and in time; that
checks both the instruction set and the cycle counts of the CPU core.

usage: m6800_ref.py roms/snd.hex rtl_log.txt [cycles] [irq_cycles]
  rtl_log.txt is the output of Vtb_sound: "E ecyc ctrl cmd" lines give the
  commands, "P ecyc reg value" lines are the RTL's PIA writes to compare with.
  irq_cycles is the length of the interrupt entry: 12 on a real 6800 (default),
  10 in the cpu68 core. With 10 the two should agree to the cycle.
"""
import sys

# cycles per opcode (Motorola MC6800 data sheet)
CYC = {}
for op in (0x01, 0x06, 0x07, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x16, 0x17, 0x19, 0x1B):
    CYC[op] = 2
CYC[0x08] = CYC[0x09] = 4
for op in range(0x20, 0x30):
    if op != 0x21: CYC[op] = 4
for op in (0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37): CYC[op] = 4
CYC[0x39] = 5; CYC[0x3B] = 10; CYC[0x3E] = 9; CYC[0x3F] = 12
UNARY = (0x0, 0x3, 0x4, 0x6, 0x7, 0x8, 0x9, 0xA, 0xC, 0xD, 0xF)
for lo in UNARY:
    CYC[0x40 | lo] = 2; CYC[0x50 | lo] = 2; CYC[0x60 | lo] = 7; CYC[0x70 | lo] = 6
CYC[0x6E] = 4; CYC[0x7E] = 3
for base in (0x80, 0xC0):
    for lo in (0, 1, 2, 4, 5, 6, 8, 9, 0xA, 0xB):
        CYC[base | lo] = 2; CYC[base | 0x10 | lo] = 3; CYC[base | 0x20 | lo] = 5; CYC[base | 0x30 | lo] = 4
    for mode, c in ((0x10, 4), (0x20, 6), (0x30, 5)):
        CYC[base | mode | 7] = c                      # STAA / STAB
CYC[0x8C] = 3; CYC[0x9C] = 4; CYC[0xAC] = 6; CYC[0xBC] = 5      # CPX
CYC[0x8D] = 8; CYC[0xAD] = 8; CYC[0xBD] = 9                     # BSR, JSR
CYC[0x8E] = 3; CYC[0x9E] = 4; CYC[0xAE] = 6; CYC[0xBE] = 5      # LDS
CYC[0x9F] = 5; CYC[0xAF] = 7; CYC[0xBF] = 6                     # STS
CYC[0xCE] = 3; CYC[0xDE] = 4; CYC[0xEE] = 6; CYC[0xFE] = 5      # LDX
CYC[0xDF] = 5; CYC[0xEF] = 7; CYC[0xFF] = 6                     # STX
IRQ_CYC = 12

H, I, N, Z, V, C = 0x20, 0x10, 0x08, 0x04, 0x02, 0x01


class Machine:
    def __init__(self, rom):
        self.rom = rom
        self.ram = [0] * 128
        self.a = self.b = 0
        self.x = self.sp = 0
        self.cc = 0xC0 | I
        self.cyc = 0
        # PIA4
        self.ddra = self.ora = self.cra = 0
        self.ddrb = self.orb = self.crb = 0
        self.irqa1 = 0
        self.pa_in = 0
        self.ca1 = 0
        self.writes = []          # (cycle, reg, value)
        self.pc = self.rd16(0xFFFE)

    # ---- bus
    def rd(self, ad):
        ad &= 0xFFFF
        if ad < 0x80: return self.ram[ad]
        if 0x80 <= ad <= 0x83:
            r = ad & 3
            if r == 0:
                if self.cra & 4:
                    self.irqa1 = 0
                    return (self.pa_in & ~self.ddra | self.ora & self.ddra) & 0xFF
                return self.ddra
            if r == 1: return (self.irqa1 << 7) | (self.cra & 0x3F)
            if r == 2: return self.orb if self.crb & 4 else self.ddrb
            return self.crb & 0x3F
        if ad >= 0xF800: return self.rom[ad - 0xF800]
        return 0xFF

    def wr(self, ad, v):
        ad &= 0xFFFF; v &= 0xFF
        if ad < 0x80: self.ram[ad] = v
        elif 0x80 <= ad <= 0x83:
            r = ad & 3
            self.writes.append((self.cyc, r, v))
            if r == 0:
                if self.cra & 4: self.ora = v
                else: self.ddra = v
            elif r == 1: self.cra = v & 0x3F
            elif r == 2:
                if self.crb & 4: self.orb = v
                else: self.ddrb = v
            else: self.crb = v & 0x3F

    def rd16(self, ad): return (self.rd(ad) << 8) | self.rd(ad + 1)
    def wr16(self, ad, v): self.wr(ad, v >> 8); self.wr(ad + 1, v)

    def set_cmd(self, cmd):
        self.pa_in = cmd & 0xF8
        new = (cmd >> 7) & 1
        rising = self.cra & 2
        if (new and not self.ca1 and rising) or (not new and self.ca1 and not rising):
            self.irqa1 = 1
        self.ca1 = new

    def irq_line(self): return self.irqa1 and (self.cra & 1)

    # ---- helpers
    def fetch(self):
        v = self.rd(self.pc); self.pc = (self.pc + 1) & 0xFFFF; return v
    def fetch16(self):
        v = self.rd16(self.pc); self.pc = (self.pc + 2) & 0xFFFF; return v
    def push(self, v): self.wr(self.sp, v); self.sp = (self.sp - 1) & 0xFFFF
    def pull(self): self.sp = (self.sp + 1) & 0xFFFF; return self.rd(self.sp)
    def flag(self, m, c): self.cc = (self.cc | m) if c else (self.cc & ~m)
    def nz(self, v): self.flag(N, v & 0x80); self.flag(Z, (v & 0xFF) == 0)
    def nz16(self, v): self.flag(N, v & 0x8000); self.flag(Z, (v & 0xFFFF) == 0)

    def add(self, a, m, carry):
        r = a + m + carry
        self.flag(H, (a ^ m ^ r) & 0x10); self.flag(C, r & 0x100)
        self.flag(V, (a ^ r) & (m ^ r) & 0x80); self.nz(r)
        return r & 0xFF

    def sub(self, a, m, carry):
        r = a - m - carry
        self.flag(C, r & 0x100); self.flag(V, (a ^ m) & (a ^ r) & 0x80); self.nz(r)
        return r & 0xFF

    def unary(self, lo, v):
        """Returns (result or None for TST)."""
        if lo == 0x0:   # NEG
            r = (-v) & 0xFF; self.nz(r); self.flag(V, r == 0x80); self.flag(C, r != 0)
        elif lo == 0x3:  # COM
            r = (~v) & 0xFF; self.nz(r); self.flag(V, 0); self.flag(C, 1)
        elif lo == 0x4:  # LSR
            r = v >> 1; self.flag(C, v & 1); self.nz(r); self.flag(V, bool(self.cc & N) != bool(self.cc & C))
        elif lo == 0x6:  # ROR
            r = (v >> 1) | (0x80 if self.cc & C else 0); self.flag(C, v & 1); self.nz(r)
            self.flag(V, bool(self.cc & N) != bool(self.cc & C))
        elif lo == 0x7:  # ASR
            r = (v >> 1) | (v & 0x80); self.flag(C, v & 1); self.nz(r)
            self.flag(V, bool(self.cc & N) != bool(self.cc & C))
        elif lo == 0x8:  # ASL
            r = (v << 1) & 0xFF; self.flag(C, v & 0x80); self.nz(r)
            self.flag(V, bool(self.cc & N) != bool(self.cc & C))
        elif lo == 0x9:  # ROL
            r = ((v << 1) | (1 if self.cc & C else 0)) & 0xFF; self.flag(C, v & 0x80); self.nz(r)
            self.flag(V, bool(self.cc & N) != bool(self.cc & C))
        elif lo == 0xA:  # DEC
            r = (v - 1) & 0xFF; self.nz(r); self.flag(V, v == 0x80)
        elif lo == 0xC:  # INC
            r = (v + 1) & 0xFF; self.nz(r); self.flag(V, v == 0x7F)
        elif lo == 0xD:  # TST
            self.nz(v); self.flag(V, 0); self.flag(C, 0); return None
        elif lo == 0xF:  # CLR
            r = 0; self.nz(0); self.flag(V, 0); self.flag(C, 0)
        else:
            raise ValueError('bad unary %x' % lo)
        return r

    def branch_taken(self, op):
        c = self.cc
        n, z, v, cy = bool(c & N), bool(c & Z), bool(c & V), bool(c & C)
        return {0x20: True, 0x22: not (cy or z), 0x23: cy or z, 0x24: not cy, 0x25: cy,
                0x26: not z, 0x27: z, 0x28: not v, 0x29: v, 0x2A: not n, 0x2B: n,
                0x2C: n == v, 0x2D: n != v, 0x2E: not z and n == v, 0x2F: z or n != v}[op]

    def step(self):
        if self.irq_line() and not (self.cc & I):
            self.push(self.pc & 0xFF); self.push(self.pc >> 8)
            self.push(self.x & 0xFF); self.push(self.x >> 8)
            self.push(self.a); self.push(self.b); self.push(self.cc)
            self.cc |= I
            self.pc = self.rd16(0xFFF8)
            self.cyc += IRQ_CYC
            return
        pc0 = self.pc
        op = self.fetch()
        if op not in CYC:
            raise ValueError('undefined opcode %02x at %04x' % (op, pc0))
        ncyc = CYC[op]
        # all bus writes of an instruction are stamped with its last cycle
        self.cyc += ncyc - 1
        hi = op >> 4
        lo = op & 15
        if op == 0x01: pass
        elif op == 0x06: self.cc = self.a | 0xC0
        elif op == 0x07: self.a = self.cc | 0xC0
        elif op == 0x08: self.x = (self.x + 1) & 0xFFFF; self.flag(Z, self.x == 0)
        elif op == 0x09: self.x = (self.x - 1) & 0xFFFF; self.flag(Z, self.x == 0)
        elif op == 0x0A: self.flag(V, 0)
        elif op == 0x0B: self.flag(V, 1)
        elif op == 0x0C: self.flag(C, 0)
        elif op == 0x0D: self.flag(C, 1)
        elif op == 0x0E: self.flag(I, 0)
        elif op == 0x0F: self.flag(I, 1)
        elif op == 0x10: self.a = self.sub(self.a, self.b, 0)
        elif op == 0x11: self.sub(self.a, self.b, 0)
        elif op == 0x16: self.b = self.a; self.nz(self.b); self.flag(V, 0)
        elif op == 0x17: self.a = self.b; self.nz(self.a); self.flag(V, 0)
        elif op == 0x19:  # DAA
            a = self.a; cf = 0
            if (a & 0x0F) > 9 or (self.cc & H): cf |= 0x06
            if a > 0x99 or (self.cc & C) or (a > 0x8F and (a & 0x0F) > 9): cf |= 0x60
            r = a + cf
            self.flag(C, (self.cc & C) or r > 0xFF); self.a = r & 0xFF; self.nz(self.a)
        elif op == 0x1B: self.a = self.add(self.a, self.b, 0)
        elif hi == 2:
            off = self.fetch()
            if off & 0x80: off -= 256
            if self.branch_taken(op): self.pc = (self.pc + off) & 0xFFFF
        elif op == 0x30: self.x = (self.sp + 1) & 0xFFFF
        elif op == 0x31: self.sp = (self.sp + 1) & 0xFFFF
        elif op == 0x32: self.a = self.pull()
        elif op == 0x33: self.b = self.pull()
        elif op == 0x34: self.sp = (self.sp - 1) & 0xFFFF
        elif op == 0x35: self.sp = (self.x - 1) & 0xFFFF
        elif op == 0x36: self.push(self.a)
        elif op == 0x37: self.push(self.b)
        elif op == 0x39: h = self.pull(); l = self.pull(); self.pc = (h << 8) | l
        elif op == 0x3B:
            self.cc = self.pull() | 0xC0; self.b = self.pull(); self.a = self.pull()
            h = self.pull(); l = self.pull(); self.x = (h << 8) | l
            h = self.pull(); l = self.pull(); self.pc = (h << 8) | l
        elif op in (0x3E, 0x3F):
            raise ValueError('WAI/SWI not supported at %04x' % pc0)
        elif hi == 4:
            r = self.unary(lo, self.a)
            if r is not None: self.a = r
        elif hi == 5:
            r = self.unary(lo, self.b)
            if r is not None: self.b = r
        elif hi in (6, 7):
            ea = (self.x + self.fetch()) & 0xFFFF if hi == 6 else self.fetch16()
            if lo == 0xE: self.pc = ea
            else:
                r = self.unary(lo, self.rd(ea))
                if r is not None: self.wr(ea, r)
        else:
            acc_b = bool(op & 0x40)
            mode = (op >> 4) & 3      # 0 imm, 1 direct, 2 indexed, 3 extended
            wide = lo in (0xC, 0xE, 0xF) or (lo == 0xD and False)
            if lo == 0xD and mode == 0 and not acc_b:      # BSR
                off = self.fetch()
                if off & 0x80: off -= 256
                self.push(self.pc & 0xFF); self.push(self.pc >> 8)
                self.pc = (self.pc + off) & 0xFFFF
                self.cyc += 1; return
            ea = None
            if mode == 0:
                ea = self.pc
                self.pc = (self.pc + (2 if wide else 1)) & 0xFFFF
            elif mode == 1: ea = self.fetch()
            elif mode == 2: ea = (self.x + self.fetch()) & 0xFFFF
            else: ea = self.fetch16()
            acc = self.b if acc_b else self.a
            res = None
            if lo == 0x0: res = self.sub(acc, self.rd(ea), 0)
            elif lo == 0x1: self.sub(acc, self.rd(ea), 0)
            elif lo == 0x2: res = self.sub(acc, self.rd(ea), 1 if self.cc & C else 0)
            elif lo == 0x4: res = acc & self.rd(ea); self.nz(res); self.flag(V, 0)
            elif lo == 0x5: self.nz(acc & self.rd(ea)); self.flag(V, 0)
            elif lo == 0x6: res = self.rd(ea); self.nz(res); self.flag(V, 0)
            elif lo == 0x7:
                if mode == 0: raise ValueError('STA immediate at %04x' % pc0)
                self.wr(ea, acc); self.nz(acc); self.flag(V, 0)
            elif lo == 0x8: res = acc ^ self.rd(ea); self.nz(res); self.flag(V, 0)
            elif lo == 0x9: res = self.add(acc, self.rd(ea), 1 if self.cc & C else 0)
            elif lo == 0xA: res = acc | self.rd(ea); self.nz(res); self.flag(V, 0)
            elif lo == 0xB: res = self.add(acc, self.rd(ea), 0)
            elif lo == 0xC:
                if acc_b: raise ValueError('undefined %02x at %04x' % (op, pc0))
                m = self.rd16(ea); r = self.x - m      # CPX: N, Z, V only
                self.nz16(r); self.flag(V, (self.x ^ m) & (self.x ^ r) & 0x8000)
            elif lo == 0xD:                             # JSR
                self.push(self.pc & 0xFF); self.push(self.pc >> 8); self.pc = ea
            elif lo == 0xE:
                v = self.rd16(ea); self.nz16(v); self.flag(V, 0)
                if acc_b: self.x = v
                else: self.sp = v
            elif lo == 0xF:
                v = self.x if acc_b else self.sp
                self.wr16(ea, v); self.nz16(v); self.flag(V, 0)
            if res is not None:
                if acc_b: self.b = res
                else: self.a = res
        self.cyc += 1


def main():
    rom = [int(l, 16) for l in open(sys.argv[1]) if l.strip()]
    events, rtl = [], []
    for line in open(sys.argv[2]):
        p = line.split()
        if not p: continue
        if p[0] == 'E': events.append((int(p[1]), int(p[3], 16)))
        elif p[0] == 'P': rtl.append((int(p[1]), int(p[2]), int(p[3], 16)))
    limit = int(sys.argv[3]) if len(sys.argv) > 3 and int(sys.argv[3]) else (rtl[-1][0] if rtl else 100000)
    global IRQ_CYC
    if len(sys.argv) > 4: IRQ_CYC = int(sys.argv[4])

    m = Machine(rom)
    ei = 0
    while m.cyc < limit:
        while ei < len(events) and events[ei][0] <= m.cyc:
            m.set_cmd(events[ei][1]); ei += 1
        m.step()
    ref = m.writes

    n = min(len(ref), len(rtl))
    print('PIA4 writes: reference %d, RTL %d' % (len(ref), len(rtl)))
    bad = [k for k in range(n) if ref[k][1:] != rtl[k][1:]]
    print('value mismatches in the first %d: %d' % (n, len(bad)))
    for k in bad[:10]:
        print('  #%d ref %s rtl %s' % (k, ref[k], rtl[k]))
    if n:
        d = [rtl[k][0] - ref[k][0] for k in range(n)]
        print('time difference RTL - reference, E cycles: first %d, last %d, min %d, max %d'
              % (d[0], d[-1], min(d), max(d)))
        # intervals between consecutive writes
        iv = [(rtl[k][0] - rtl[k - 1][0]) - (ref[k][0] - ref[k - 1][0]) for k in range(1, n)]
        nz = [k for k, v in enumerate(iv) if v]
        print('intervals that differ: %d of %d' % (len(nz), len(iv)))
        for k in nz[:12]:
            print('  after #%d: ref %s -> %s, rtl %s -> %s (diff %+d)' % (k, ref[k], ref[k + 1], rtl[k], rtl[k + 1], iv[k]))

if __name__ == '__main__':
    main()
