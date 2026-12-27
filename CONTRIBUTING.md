# Contributing to JTCORES

JTCORES replicates the hardware of arcade boards on FPGA. The reference is always the original PCB: its schematics, its chips and measurements taken on it. MAME is a useful second source, but a core is not expected to copy an emulator.

## Reporting a Problem

Open an [issue](https://github.com/jotego/jtcores/issues/new/choose) with the form that matches. The forms ask for the data needed to reproduce a problem: core, game, platform, core version, video output and what the original hardware does.

- One game and one problem per issue.
- Questions about installing or using a core go to the [discussions](https://github.com/jotego/jtcores/discussions), and so do requests for new arcade systems.
- Compiled cores and the list of games are in [JTBIN](https://github.com/jotego/jtbin). ROM files are never provided, so please do not ask for them or attach them.

## Preparing the Environment

The build and simulation tools are part of [JTFRAME](modules/jtframe/README.md). Follow its [compilation guide](modules/jtframe/doc/compilation.md) to install the prerequisites, then from the root of the repository:

```bash
git submodule update --init --recursive
source setprj.sh
```

`setprj.sh` must be sourced in every shell before compiling or simulating.

## Where to Make a Change

| Path               | Contents                                               |
|--------------------|--------------------------------------------------------|
| `cores/<core>/hdl` | Verilog sources of the core                            |
| `cores/<core>/cfg` | Core description: memory, macros, MRA generation       |
| `cores/<core>/ver` | Simulation folders, one per game                       |
| `cores/<core>/sch` | KiCAD schematics measured on the PCB                   |
| `modules/`         | Blocks shared by the cores: CPUs, sound chips, JTFRAME |

- The folders `cores/<core>/<target>/`, such as `mister` or `pocket`, are generated. Change the original sources instead.
- CPUs, sound chips and video blocks in `modules/` are used by many cores. Fix a fault of a shared module there, not in the core that showed it, and say in the pull request which other cores use the module.
- Do not commit generated files, ROM data or traces derived from ROM files.

## Checking a Change

Run the checks that match the change before sending it:

```bash
lint-one.sh <core>
simunit-all.sh --only <name>
```

- `lint-one.sh` runs the Verilator linter on one core.
- `simunit-all.sh --only` runs the unit tests whose file list contains the given word, for instance the name of the module changed.
- `jtsim`, in `cores/<core>/ver/<setname>`, simulates the whole core. Check that the frames have an image and that the audio has sound before comparing them.
- `jtcore <core> -<target>` compiles the core for one FPGA platform. Say in the pull request which platform and game were tested on hardware, if any.

A fix for a shared module should come with a unit test that fails without it.

## Commits

Commit messages follow this format, with a short description in the imperative mood:

```
type(scope): description
```

- `type` is one of `feat`, `fix`, `docs`, `style`, `chore`, `refactor` or `test`.
- `scope` is the core or module changed, such as `cps1` or `jtframe`.

For example: `fix(kicker): reset the sprite counter at the start of each line`.

## Pull Requests

- Keep each pull request to one subject. Unrelated fixes go in separate ones.
- Fill in the template: what changes, which cores are affected and how it was verified.
- The checks of the repository run on every pull request and must pass.
- Contributions are accepted under the [license](LICENSE) of the repository.
