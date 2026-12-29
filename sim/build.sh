#!/bin/sh
# Build the Verilator models. Needs GHDL, Verilator, make and g++ (on
# Windows, MSYS2 ucrt64). Run from the sim directory.
#
#   sh build.sh [tmpdir [shell]]
#
# GHDL turns the three VHDL cores into Verilog so that Verilator can read them.
# Four programs are built, or with "shell" only the last:
#   obj_main/Vtb_main    main board (video out)
#   obj_sound/Vtb_sound  sound board (audio out)
#   obj_sound_mame/Vtb_sound  the same with the analog model set to do exactly
#                        what MAME does, for compare.py
#   obj_shell/Vtb_shell  the core with MiSTer's hps_io (picture position)
#
# When MSYS2's make is started from another shell (Git Bash), g++ can end up
# without TMP/TEMP and fail with "Cannot create temporary file". Passing a
# temporary directory as the first argument hands it to the compiler directly.
set -e
mkdir -p gen out
ghdl synth --std=08 -fsynopsys --out=verilog ../rtl/chips/pia6821.vhd -e pia6821 > gen/pia6821.v 2> gen/pia6821.log
ghdl synth --std=08 --out=verilog ../rtl/chips/mc6845.vhd -e mc6845 > gen/mc6845.v 2> gen/mc6845.log
ghdl synth --std=08 -fsynopsys --out=verilog ../rtl/cpu/cpu68.vhd -e cpu68 > gen/cpu68.v 2> gen/cpu68.log

VFLAGS="--cc --exe -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -I../rtl/sound"
MAIN="../rtl/spiders_clocks.sv ../rtl/spiders_dpram.sv ../rtl/spiders_video.sv ../rtl/spiders_main.sv ../rtl/cpu/mc6809i.v ../rtl/cpu/jtframe_hd6309_arith.v gen/pia6821.v gen/mc6845.v"
SOUND="../rtl/spiders_clocks.sv ../rtl/spiders_dpram.sv ../rtl/spiders_sound_board.sv ../rtl/sound/spiders_sound.v ../rtl/sound/snd_555_astable.v ../rtl/sound/snd_rc.v ../rtl/sound/snd_diode_rc.v ../rtl/sound/snd_kmul.v ../rtl/sound/snd_lfsr_noise.v ../rtl/sound/snd_mfb_bandpass.v gen/pia6821.v gen/cpu68.v"

# The core as MiSTer sees it. sync_fix is cut out of sys_top.v, which needs the whole board.
awk '/^module sync_fix/,/^endmodule/' ../sys/sys_top.v > gen/sync_fix.v
echo '`define BUILD_DATE "000000"' > gen/build_id.v
SHELL_SRC="../Arcade-Spiders.sv ../rtl/spiders_sync_adjust.sv ../rtl/spiders_new_vmode.sv gen/sync_fix.v ../sys/hps_io.sv ../sys/arcade_video.v ../sys/video_mixer.sv ../sys/gamma_corr.sv ../sys/scandoubler.v ../sys/hq2x.sv ../sys/video_freezer.sv $MAIN"

build() {   # $1 = top, $2 = Mdir, $3 = C++ file, $4 = sources, $5 = tmpdir, $6 = extra flags
	verilator $VFLAGS $6 --top-module $1 --Mdir $2 -CFLAGS "-O2" $1.sv $4 $3
	if [ -n "$5" ]; then
		make -C $2 -f V$1.mk -j 4 CXX="env TMP=$5 TEMP=$5 g++" LINK="env TMP=$5 TEMP=$5 g++"
	else
		make -C $2 -f V$1.mk -j 4
	fi
}

# The builds are independent, so they run at the same time.
if [ "$2" != shell ]; then
build tb_main  obj_main       sim_main.cpp  "$MAIN"  "$1" & p1=$!
build tb_sound obj_sound      sim_sound.cpp "$SOUND" "$1" & p2=$!
build tb_sound obj_sound_mame sim_sound.cpp "$SOUND" "$1" -GMAME_COMPAT=1 & p3=$!
fi
build tb_shell obj_shell      sim_shell.cpp "$SHELL_SRC" "$1" "-Wno-PROCASSWIRE -DMISTER_FB=1 -Igen -I.." & p4=$!
rc=0
for p in $p1 $p2 $p3 $p4; do wait $p || rc=1; done
exit $rc
