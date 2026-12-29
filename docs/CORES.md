# Third-party code

| Part | File | Source | Licence |
|---|---|---|---|
| MC6809 (main CPU) | `rtl/cpu/mc6809i.v`, `rtl/cpu/jtframe_hd6309_arith.v` | `jotego/jtcores`, `modules/jtframe/hdl/cpu/` @ `660989b` and `7981de9`. Greg Miller's core with Jose Tejada's changes | BSD (Greg Miller), GPL-3.0 (changes) |
| MC6821 PIA | `rtl/chips/pia6821.vhd` | `MiSTer-devel/Arcade-Exidy2_MiSTer`, `modules/pia/` @ `2d79a06`. John Kent's core, revision 0.0.3 by DarFpga | GPL |
| MC6802 (sound CPU) | `rtl/cpu/cpu68.vhd` | `MiSTer-devel/Arcade-Defender_MiSTer`, `rtl/` @ `be3b779`. John Kent's core | GPL |
| MC6845 CRTC | `rtl/chips/UM6845R.v` | `MiSTer-devel/Amstrad_MiSTer`, `rtl/` @ `6c46714`. Sorgelig | GPL-2.0 or later |
| MiSTer framework | `sys/` | `MiSTer-devel/Template_MiSTer` @ `811fc6e` | GPL |
| MAME sound reference | `sim/mame_ref.py` | Port of MAME's `spiders_a.cpp` and discrete sound nodes. Simulation only, not in the FPGA | BSD-3-Clause (below) |

The hardware files are unmodified copies.

## Notes

- **MC6809:** also contains an HD6309 mode, off here, which is why it needs `jtframe_hd6309_arith.v`.
- **MC6821:** the core does not export "port A was read". The graphics ROM port needs that strobe, so `rtl/spiders_main.sv` decodes it outside the PIA, from CS, R/W, RS and a shadow of CRA bit 2.
- **MC6802:** the sound program has no timer. Every pitch and duration comes from software loops, so the cycle counts set the sound. `sim/m6800_ref.py` is an independent 6800 interpreter with the data sheet's cycle counts. The core enters an interrupt in 10 cycles where the data sheet says 12 (2.7 us at 750 kHz). With the reference set to 10, a 26 s game run agrees on all 49,589 PIA writes, to the cycle.
- **MC6802 clocking:** the core changes state on the falling edge of its clock and has a `hold` input instead of a clock enable. `rtl/spiders_sound_board.sv` gives it the inverted system clock and holds it except on the 750 kHz enable.

- **MC6845:** the core is written for the Amstrad CPC and has two chip types. Type 0 is used here: its syncs, display enable and addresses are the same as those of the 6845 core used before (hoglet67's), for every value the game's position switches can give.

## BSD-3-Clause (MAME)

Copyright Derrick Renaud, Hans Andersson, K.Wilkins, Couriersud, Frank Palazzolo.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
3. Neither the name of the copyright holder nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
