# Argus board diagnostics

Start with the CPU board's ROM 2 at IC44. Leave ROM 1 at IC20 and all
other ROMs fitted. The main diagnostic runs without a second PicoROM.
Power the PCB off before changing any ROM. Match the socket notch.

## Build and test

Run from this directory with Python 3 and SDCC (sdasz80, sdldz80, makebin).

```sh
python3 build.py build
python3 check.py
```

The optional regression uses Pillow, MAME (tested with 0.289) and a local
Argus set at `$MAME_ROMS/argus.zip` or `$ARGUS_ZIP`. It substitutes both
diagnostics in a temporary archive, emulates the command register and
checks the screens and marker reads. It injects faults in each tested RAM
area, a banked ROM and a captured packet. Building needs no game data.

## Load a 28-pin PicoROM

Use the mirrored 64 KiB images for the 27C512 emulation. The native IC44
image is 32 KiB and IC20 is 16 KiB. Check the unit name and recorder support
with `jtutil picorom units`. Set `MAIN` to the IC44 unit name.

For an optional pin readback, seat the loose unit in the programmer with
the correct DIP28 placement. Set the programmer device to
`AM27C512@DIP28` in the lab configuration. Only use this command on the bench.

```sh
jtutil picorom load "$MAIN=build/argus-ic44-64k.bin" --size 64k --bench --xgecu
```

The image is volatile. Once fitted, load with board power off, keep USB
connected, and wait for USB verification before applying board power.

```sh
jtutil picorom load "$MAIN=build/argus-ic44-64k.bin" --size 64k
```

## Run

The main Z80 tests E000–FFFF before using the stack. It then tests text
D000–D7FF, BG1 D800–DFFF, object palette C400–C4FF, palette C800–CBFF
and the high nibble of CC00–CFFF. Each region gets 55, AA and two
address-dependent patterns. A main RAM failure stops the sequence.
The other tests report the first failing address, expected and actual
data, six 16 KiB bank CRCs (ROMs 3–5) and interrupts at 08 and 10.

The screens cycle automatically. Start advances and holds, P1 button 1
holds, and P1 button 2 resumes cycling. To hold a gray field from USB
while the board is running, use the recorder firmware and the same image.

```sh
jtutil picorom capture "$MAIN" build/argus-ic44-64k.bin --base 0xfc00 --duration 5s --send 2 --json > gray.json
python3 report.py < gray.json
```

Omit `--send` to observe only. Commands 0 to 7 select report, bars with
16 gray levels, gray, white, red, green, blue and black respectively.
A resumes cycling. R restarts the tests (allow at least 7 seconds).
Check the reported page after a command. A transition takes 16 frames.

IC44 pin 1 selects the upper half of the 64 KiB image. The reserved
communication window at Z80 7C00 maps to FC00. The Z80 reads a command
at 7E00 and transmits bytes by reading 7F00 plus the byte value. Normal
reports carry a CRC and repeat every 32 vertical interrupts. The rate
estimate uses the spacing between reports. A missing packet alone cannot
distinguish a stopped CPU from a recorder or socket problem.

## Optional sound CPU

Fit a second unit at IC20 with the board off. Keep JP1 as fitted.
Load `build/argus-ic20-64k.bin` and capture on that unit without a command.
Allow 8 seconds. The Z80 window at 3C00 maps to FC00 or BC00 depending on
the level at pin 27. The sound diagnostic tests 8000–87FF and reports
the sound latch reading. It does not exercise the analog audio path.

Passing these checks leaves the graphics ROMs, object frame buffers,
analog RGB levels, sync waveform and display chain to be tested separately.
