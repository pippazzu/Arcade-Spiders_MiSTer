"""Unpack the Spiders ROM set into hex files for the simulation.

usage: python mkroms.py <spiders.zip> <outdir> [set]
set = spiders (default), spiders2, spiders3 or spinner
"""
import sys, zipfile, os

SETS = {
    'spiders':  (['sp-ic74', 'sp-ic73', 'sp-ic72', 'sp-ic71'],
                 ['sp-ic33', 'sp-ic25', 'sp-ic24', 'sp-ic23', 'sp-ic22', 'sp-ic21', 'sp-ic20'], ['sp-ic3']),
    'spiders2': (['sp-ic74', 'spiders2/sp2.bin', 'sp-ic72', 'spiders2/sp4.bin'],
                 ['sp-ic33', 'sp-ic25', 'sp-ic24', 'sp-ic23', 'sp-ic22', 'sp-ic21', 'sp-ic20'], ['sp-ic3']),
    'spiders3': (['spiders3/sp-ic74.bin', 'spiders3/sp-ic73.bin', 'spiders3/sp-ic72.bin', 'spiders3/sp-ic71.bin'],
                 ['spiders3/sp-ic33.bin', 'spiders3/sp-ic25.bin', 'sp-ic24', 'sp-ic23', 'sp-ic22', 'sp-ic21', 'sp-ic20'],
                 ['spiders3/sp-ic3.bin']),
    'spinner':  (['spinner/sp01-100.r1', 'spinner/sp02-99.s1', 'spinner/sp03-98.t1', 'spinner/sp04-97.v1'],
                 ['spinner/sp05-25.k8', 'spiders3/sp-ic25.bin', 'sp-ic24', 'sp-ic23', 'sp-ic22', 'sp-ic21', 'sp-ic20'], ['sp-ic3']),
}

def main():
    zpath, out = sys.argv[1], sys.argv[2]
    name = sys.argv[3] if len(sys.argv) > 3 else 'spiders'
    main_parts, gfx_parts, snd_parts = SETS[name]
    z = zipfile.ZipFile(zpath)
    os.makedirs(out, exist_ok=True)
    for fn, parts in (('main.hex', main_parts), ('gfx.hex', gfx_parts), ('snd.hex', snd_parts)):
        data = b''.join(z.read(p) for p in parts)
        with open(os.path.join(out, fn), 'w') as f:
            f.write('\n'.join('%02x' % b for b in data) + '\n')
        print(fn, len(data), 'bytes')

main()
