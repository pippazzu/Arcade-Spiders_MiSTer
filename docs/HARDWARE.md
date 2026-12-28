# Spiders hardware

What the boards do, where that is known from, and where the core differs from MAME.

## Sources

- **Schematics:** the US manual (Venture Line) has the only logic drawings found, as poor photocopies. Most IC numbers and connections are readable, many resistor and capacitor values are not. The drawings are by Fuji Electronics Industry, 1981.
- **MAME:** `spiders.cpp` and `spiders_a.cpp`. Its sound values come from a separate redrawn schematic, credited there to Don Maeby. Where the original drawing can be read, the two agree.
- **Recording:** the only recording of a real cabinet found, <https://www.youtube.com/watch?v=8PlPlQ0Jsq8>, filmed with a camera in front of the machine.
- **Galaxian schematics:** the Spiders sound board is Galaxian's sound section with a CPU added.

## Main board

| Part | Details |
|---|---|
| CPU | MC6809 at 2.8 MHz, from an 11.2 MHz crystal |
| Video | MC6845 at 700 kHz, 5.6 MHz pixels, 360 x 276 total, 256 x 224 visible, 3-bit RGB. 48 KB of RAM is both work RAM and a 3-plane bitmap |
| PIA1 | Controls |
| PIA2 | Graphics ROMs, read one byte at a time through four 74LS161 address counters; flip screen |
| PIA3 | Sound board: five voice enables (port A) and the command to the sound CPU (port B) |
| NVRAM | 8 bytes at `$C020`, as in MAME. The board has a 1K x 4 CMOS chip, and its address decoding cannot be read |

The address decoding, the PIA connections, the video address wiring and the timing of IC60 (74123) follow MAME. These places are marked "MAME" in the source.

**Coins:** PIA1 PA0 is the coin switch, and the game applies the coinage DIP switches to it. PA1, which MAME uses as the coin input, is the PCB's bypass button and always adds one credit.

## Sound board (A-42)

An MC6802 at 750 kHz with a 2 KB ROM drives the web tone through PIA4. The other voices are analog circuits, switched directly by the main board.

| Voice | Circuit |
|---|---|
| Web tone | 8-bit preset counter, then a 4-bit counter into a resistor DAC. PIA4 PA0-PA2 switch three of the four bits |
| Fire | 555 with noise and an envelope on its control voltage |
| Explosion | Noise through a decaying envelope and a band-pass filter |
| Super web explosion | 555 with noise on its control voltage, decaying envelope |
| Super web | 555 swept by a free-running 555 LFO |
| X | The other half of the super web chip, on the same LFO |
| Noise | 17-bit shift register at 3 MHz, sampled at 3.75 kHz |

### Differences from MAME

Measured on the recording:

| Item | MAME | Recording | Core |
|---|---|---|---|
| Web tone clock | 6 MHz / 21 | 6 MHz / 20.00 (eight start melodies, 19.99 to 20.02) | / 20, a tap of the divider chain |
| Web tone bits | QA, QB and QD | QA, QB and QC. QD is never heard | QA, QB and QC |
| Super web waveform | Capacitor voltage | Square: third harmonic about 10 dB down, second harmonic absent near 50% duty cycle | Square output |
| LFO gain | 1 | 57/47, clipped at 3.7 V, fits best over 17 sweeps | 57/47, clipped at 3.7 V |
| Fire | 360 Hz, silent after 18 ms | About 3.05 kHz gliding to 2.5 kHz, fading about 4 dB per 100 ms | Galaxian's FIRE circuit: 3 kHz to 2.8 kHz, 4.4 dB per 100 ms |
| Explosion | No filter | Noise from about 550 to 1650 Hz, fading 96 dB/s | Band-pass at 1.1 kHz |
| Super web explosion | Cut off at a threshold | Smooth fade, 33 dB/s | Fades with the envelope |
| Levels, relative to super web | Not weighted | Web melody -9 dB, explosion -3.5 dB, super web explosion +9 dB, fire -5 dB | As the recording |

### Accuracy

- The web tone clock, its counter bits and the super web waveform are certain.
- Levels are good to about 3 dB.
- Everything above 1.7 kHz is some 15 dB weaker in the recording. The board, the speaker, the room or the camera can each be the reason, so the levels are matched as heard and not corrected.
- Component values derived from fades and filters are equivalents, not the board's own parts. They are marked MEASURED in `rtl/sound/spiders_sound.v`.

### Not known

- **X:** not found in the recording. It is assumed to work like super web.
- **Low notes of the web tone:** weaker in the recording than the DAC resistors explain. Two high-pass poles at 800 Hz cover part of it.
- **Treble filtering and mixer resistors:** not readable on the schematic.

## DIP switches

The labels in the MRAs follow the manual and the game program. MAME's differ for Play Mode, Spiders to Complete Belt and Bonus Life.

- **Giant Spiders:** sets 1 and 2 test the switch the other way round from set 3 and Spinner.
- **Belt:** Spinner has its own table: 14, 10, 8 and 16.
- **Vertical Adjust:** moves the vertical sync in steps of 8 lines. 1 to 3 move the picture up, 7 to 4 down.
- **Horizontal Adjust:** changes the width of the horizontal sync.
