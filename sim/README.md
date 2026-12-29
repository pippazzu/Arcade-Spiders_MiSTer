# Simulation

Three Verilator models, all with the real ROMs. The first two leave out the MiSTer framework:

- `Vtb_main`: the main board (`rtl/spiders_main.sv`: CPU, PIAs, graphics ROM port, CRTC video).
  Writes the picture as PPM files and the values it sends to the sound board as a script.
- `Vtb_sound`: the sound board (`rtl/spiders_sound_board.sv`: sound CPU, PIA4, tone counter,
  noise, analog voices). Reads such a script and writes a WAV file.
- `Vtb_shell`: the core as MiSTer sees it (`Arcade-Spiders.sv` with the real `hps_io` and
  `arcade_video`, without sound). Checks that MiSTer knows where the picture is.

The first two are separate because the sound board only listens: nothing goes back to the main board.

## Tools

- GHDL (turns the three VHDL cores into Verilog)
- Verilator, make and g++
- Python 3 (to unpack the ROMs), with numpy for `compare.py`

On Windows they can all come from MSYS2 (ucrt64).

## Main board

Run from this directory:

```sh
python mkroms.py spiders.zip roms      # or: ... roms spiders2 | spiders3 | spinner
sh build.sh                               # or: sh build.sh <tmpdir>, see the note in build.sh
./obj_main/Vtb_main 600 0 25               # 600 frames, dump every 25th frame from frame 0
./obj_main/Vtb_main 1000 420 20 play.txt   # with an input script
```

Output:

- `out/frame_NNNN.ppm`: the whole raster (400 x 300), blanking in dark colours. The picture is
  not rotated; the game's monitor is mounted sideways.
- `out/snd_script.txt`: every change of the two sound ports, for `Vtb_sound`.
- On the console: every I/O write of the first 400 and all CRTC writes, then one line per frame
  with the frame length, the raster size, the visible size, and the interrupt count.

The input script has one line per change: `frame in0 in1`, the last two in hex.
`in0` is PIA1 port A (01 coin, 02 coin bypass: always one credit, 04 service, 08 fire 1, 10 fire 2, 20 start 1, 40 start 2) and
`in1` is PIA1 port B (01 right 2, 02 left 2, 04 left 1, 08 right 1).

The DIP switches default to MAME's (`FF 7F 00`) and can be set with the environment variables
`DSW1`, `DSW2`, `DSW3` (hex). `DSW3=01` is flip screen.

About 600 frames (10.6 s of game time) take one minute.

## Sound board

```sh
./obj_sound/Vtb_sound snd_voices.txt out/voices.wav > out/voices.log    # each voice in turn
./obj_sound/Vtb_sound snd_game.txt   out/game.wav   > out/game.log      # a recorded game
```

The script has one line per change: `time_ms ctrl cmd` (hex), then `time_ms end`. `ctrl` is the
main board's PIA3 port A (10 fire, 08 explosion, 04 super-web explosion, 02 super web, 01 "X"),
`cmd` is PIA3 port B, the command to the sound CPU. `snd_game.txt` is the `out/snd_script.txt` of
`Vtb_main 1500 600 100 play2.txt` (attract mode, a coin, a game with firing). The sound program
waits 4.2 s after reset before it does anything.

The WAV is 48 kHz mono. The log lists, with the time in sound-CPU E cycles (750 kHz): `E` script
events, `P reg value` writes to PIA4, `R value` reads of PIA4 port A, `I` interrupts. One second
of sound takes about eight seconds to simulate.

### Checks

**Sound CPU.** `m6800_ref.py` is a 6800 interpreter written for this purpose, with the cycle counts
of the Motorola data sheet. It reads the commands from a `Vtb_sound` log, runs the sound ROM, and
compares its PIA4 writes with the log's, value and time:

```sh
python m6800_ref.py roms/snd.hex out/game.log
```

**Analog voices.** `mame_ref.py` is MAME's Spiders sound graph (`spiders_a.cpp` and the
discrete nodes it uses) ported to Python. It takes the voice enables and the PIA4 writes from a
`Vtb_sound` log, so the CPU side is common and only the analog models differ. `compare.py` prints
level, strongest frequency and spectrum shape for each stretch of the script:

```sh
python mame_ref.py out/voices_mame.log out/voices_ref.wav 7.0
python compare.py snd_voices.txt out/voices_mame_rtl.wav out/voices_ref.f32
```

`obj_sound_mame/Vtb_sound` is the same board built with `MAME_COMPAT=1`, which makes the analog
model and the web tone clock do exactly what MAME does. That build is the one to compare with the
reference. The default build differs from MAME on purpose: it follows a recording of a real cabinet
(see the header of `rtl/sound/spiders_sound.v`).

The measurements on the recording are in [docs/HARDWARE.md](../docs/HARDWARE.md).

## Picture position

In Direct Video, MiSTer tells an external scaler where the picture is. It has to read that place
again whenever a position option or the game's position DIP switches move the picture:

```sh
sh test_shell.sh          # one to two minutes, prints PASS or FAIL
```

It changes the options as MiSTer does, reads the position as Main_MiSTer does, and compares it with
the picture on the VGA pins. `sim_shell.cpp` lists the steps a run can take. The last column is the
number of rows left by the window that `sys_top.v` puts on Direct Video: it closes three lines before
the vertical sync, so the last two rows are cut off at V-Pos 0 and all are there from -2 on.
