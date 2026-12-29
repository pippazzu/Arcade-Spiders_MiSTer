# Spiders (Sigma, 1981) for MiSTer

MiSTer FPGA core for Sigma's Spiders (1981), based on the original schematics, and on MAME's driver where they can't be read. The sound is matched to a recording of a real cabinet.

## Sound

The sound board is Galaxian's sound section with a 6802 CPU added. Each analog circuit is modelled from its parts and runs live on the FPGA.

MAME's sound for this game is incomplete. The core follows the recording where the two differ: the pitch of the web tone, the fire sound, both explosions, the super web sweep and the levels. One voice, called X on the board, was not found in the recording and is a guess. Details are in [docs/HARDWARE.md](docs/HARDWARE.md).

## Controls

| Cabinet | MiSTer |
|---|---|
| Left / right | D-pad |
| Fire | A |
| 1 player start | Start |
| 2 player start | Select |
| Coin | R |
| Service | L |

## Video

The original monitor lies on its side. On HDMI the picture is turned upright by default. On a CRT it is always sideways, so the CRT has to be turned.

- **Orientation:** Horz leaves the HDMI picture sideways.
- **Flip Screen:** turns the HDMI picture 180 degrees, with Orientation set to Horz. The DIP switch of the same name turns the game itself, on every output.
- **Analog Video H-Pos, V-Pos:** move the picture on a CRT. V-Pos only moves it up, because the game starts the vertical sync right after the last visible line.
- **Analog H-Sync:** Original is the game's own 10 us pulse. Short is 4.6 us, the usual 15 kHz width, for CRTs that show wrong colours or do not lock.

## DIP switches

- **Play Mode, Spiders to Complete Belt, Bonus Life:** labelled as in the manual. MAME has some of these swapped.
- **Giant Spiders:** sets 1 and 2 read this switch the other way round from set 3 and Spinner, so the choices differ.
- **Vertical Adjust, Horizontal Adjust:** the board's own coarse picture position. Leave them at 0 and use the Video menu.

## Not on the original board

The Video menu's position and sync options. The board's battery-backed memory is not saved.

## Documentation

- [docs/HARDWARE.md](docs/HARDWARE.md): what the boards do, and what was measured on the recording.
- [docs/CORES.md](docs/CORES.md): third-party code and licences.
- [sim/README.md](sim/README.md): simulations of the main board and the sound board.

## Files

`releases/` holds the core and the launcher for Spiders. Sets 2 and 3 and the bootleg Spinner are in `releases/_alternatives/_Spiders/`.

## Building

Template_MiSTer, Quartus 17.0: open `Arcade-Spiders.qpf` and compile.

## Credits

Uses Template_MiSTer by Sorgelig, the 6809 core by Greg Miller and Jose Tejada, the 6802 and 6821 cores by John Kent, and the 6845 core by Mike Stirling and David Banks. Thanks to the MAME team for the Spiders driver.

This core is licensed under GPLv3, except the 6845 core, which is for non-commercial use only.

Vibecoded.
