# Pole Position (JTPOLE)

FPGA version of the Namco/Atari Pole Position and Pole Position II arcade
boards by Jose Tejada. Supported sets: polepos, poleposj, poleposa1,
poleposa1n, poleposa2, topracer, topracera, ppspeed, polepos2, polepos2a and
polepos2b.

The core follows the PCB schematics. `doc/mame-diffs.md` lists where it
differs from MAME on purpose.

Hardware notes:

| file                     | contents                                       |
|--------------------------|------------------------------------------------|
| `doc/cpu.md`             | Z80 and Z8002 maps, T-state, customs, ADC, NVI |
| `doc/bus.md`             | shared bus model, its benches and boot results |
| `doc/video.md`           | sync chain, tiles, road and sprites            |
| `doc/sound.md`           | WSG, engine, sound customs and analogue model  |
| `doc/schematic-index.md` | schematic sheets                               |

## Controls

| control        | input                                                               |
| -------------- | ------------------------------------------------------------------- |
| steering wheel | spinner or mouse (dial), D-pad left/right, or left analogue stick X |
| gas pedal      | button 1 (Gas), or right analogue stick up                          |
| brake pedal    | button 2 (Brake), or right analogue stick down                      |
| gear shift     | button 3 (Gear)                                                     |
| coin, start    | the usual coin and start buttons                                    |

- The D-pad sends four steering units per frame while held, like MAME's
  default dial key speed. The joystick buttons never turn the dial
  (`JTFRAME_DIAL_NOJOY`), so Brake and Gear do not steer.
- The DIP switch **Steering** selects the control:
  - **Spinner** (default): the dial and the D-pad turn the wheel, as the
    free-spinning wheel of the cabinet. The game adds each change of the
    wheel count to the car heading.
  - **Analog stick**: the left analogue stick X sets the car heading
    directly: centre the stick and the car goes straight. A patch of the
    sub1 ROM (in the MRA) makes the game read the stick instead of adding
    the wheel changes. The dial and the D-pad no longer turn the car; they
    still move the wheel count that the course selection and the service
    test read. The Pocket menu has no room for this switch in the Pole
    Position II sets, which keep Spinner.
- Gas and Brake buttons ramp the pedal by 0x10 per frame (full in nine
  frames) instead of jumping.
- The Gear button works as the two-position shifter (`JTFRAME_LEVER=3`).
  The OSD option **Gear button** (MiSTer and Pocket) selects **Toggle**,
  where each press changes gear as in MAME, or **Hold**, where the shifter
  follows the button: low gear while released, high gear while held. The
  game starts in low gear. Other targets use Toggle.
- The core shows the gear as HIGH or LOW at the bottom-right corner during
  races. The board has no such indicator: turn it off with the DIP switch
  **Gear Indicator**.
