# RoboCop Adaptive Rate prototype

The Adaptive Rate MRA targets World revision 4 and uses the existing
10 MHz `jtcop` core. It selects a step of one or two VBlanks before reading
input and updating gameplay. The video raster stays at 57.45 Hz.

The governor measures the main CPU's idle time before VBlank. It falls
back when the previous budget was tight and waits for six consecutive
updates with spare time before speeding up. It changes rate at the end of
a pair of half-steps so the original integer countdowns keep their phase.
It lets a late sprite list reach DMA before starting the next update.

The 68000 handles per-step collisions using the original HuC6280 box
tables and damage rules. It snapshots the player header at the original
send point and runs the checks at the original receive point. The HuC6280
still handles the other mailbox commands. Sprite transforms and sprite
list copies are optimized without omitting components.

MAME tests cover the stage 1 attract loop and scripted runs on all six
later action maps. They exercise both rates and show that busy scenes
can still exceed a nominal step budget. The tests do not establish full
gameplay equivalence or FPGA timing.

Generate both MRAs with `jtframe mra cop --setname robocop`. After editing
the assembly or profile, regenerate the manifest using local MAME ROMs
and GNU 68000 binutils.

```sh
jtframe mra cop --patch --skipROM --skipPocket --setname robocop \
  --path /path/to/mame/roms
```
