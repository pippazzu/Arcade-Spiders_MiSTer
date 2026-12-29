#!/bin/sh
# Direct Video: MiSTer has to know where the picture is after every change of a
# setting that moves it. Run after build.sh, from this directory; one
# to two minutes, eight runs at a time. See sim_shell.cpp for the steps.
#
#   sh test_shell.sh [program]
P=${1:-./obj_shell/Vtb_shell}
mkdir -p out
rm -f out/shell_*.log
n=0; pids=
t() { n=$((n + 1)); $P "$@" > out/shell_$n.log 2>&1 & pids="$pids $!"; }
t 1 0 hpos=1 hpos=31 hpos=32 hpos=63 hpos=0
t 1 0 short=1 hpos=31 short=0 hpos=32,phase=700000 short=1,phase=3000
t 1 0 vpos=1 vpos=31 vpos=15,phase=3000 vpos=0,phase=700000
t 1 0 vpos=5,hpos=9,short=1 aspect=1 flip=1 vpos=0,hpos=0,short=0
t 1 0 vpos=1,for=2 vpos=2,for=1 hpos=5,for=3 hpos=6,for=1 vpos=3
DSW3=24 t 1 0 for=215
t 1 1 hpos=20 vpos=20 short=1 fx=2
t 0 0 hpos=20 vpos=20 short=1 fx=2
rc=0
for p in $pids; do wait $p || rc=1; done
for i in $(seq $n); do echo "run $i"; cat out/shell_$i.log; done
[ $rc = 0 ] && echo PASS || echo FAIL
exit $rc
