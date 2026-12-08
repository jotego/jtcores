# RoboCop Full Rate prototype

The Full Rate MRA targets the World revision 4 ROM set. It runs the game
loop once per VBlank at the board's 57.45 Hz refresh and uses the existing
10 MHz `jtcop` core. The regular MRA is still available.

The patch retimes player movement, jumping, player projectiles, and
recorded attract inputs. It also simplifies playfield tile addressing and
packs HuC6280 transfers. Timing was measured on the stage 1 attract
sequence. The generated ROM missed some update deadlines in the MAME
attract loop. A 67-frame FPGA simulation checkpoint met its deadlines at
10 MHz. Enemy behavior, later stages, and full-game timing equivalence
still need validation.

Generate both MRAs with `jtframe mra cop --setname robocop`. After editing
the assembly or profile, regenerate the manifest using local MAME ROMs
and GNU 68000 binutils.

```sh
jtframe mra cop --patch --skipROM --skipPocket --setname robocop \
  --path /path/to/mame/roms
```
