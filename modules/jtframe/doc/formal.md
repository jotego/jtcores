# Formal verification

Run from the repository root. No project setup or submodule download is needed
for the current suites.

    modules/jtframe/bin/formalunit.sh --list
    modules/jtframe/bin/formalunit.sh --install --jobs 4
    modules/jtframe/bin/formalunit.sh --install --only cache_formal
    modules/jtframe/bin/formalunit.sh --install --run modules/jtframe/ver/sdram/formal -- refresh0_prove refresh1_prove

The Ubuntu client installer (`bin/install/jotego_20.04.sh`) and both CI
workflows use `devops/formal-tools.sh`. On Linux x86-64 and ARM64 it verifies
the SHA-256 of the matching OSS CAD Suite archive and installs it atomically
under `$XDG_CACHE_HOME/jtframe` or `~/.cache/jtframe` for the current user.

With `setprj.sh` sourced, run `formalunit.sh` from any directory. It uses
`sby` on PATH if present, otherwise the cached suite. Use `--install` to
select the pinned version and download it if missing. The runner changes
PATH only for its own process so the suite's Icarus and Verilator do not
override the client installations in other shells.

To use the tools interactively:

    tools=$(modules/jtframe/devops/formal-tools.sh)
    export PATH="$tools:$PATH"

## Adding and running suites

Place an empty `.formalunit` file and one or more `.sby` files in a dedicated
test directory under modules or cores. Keep RTL paths relative to that
directory. Include the harness, properties and a short description of the
environment assumptions. Pair assertions with cover goals that witness the
intended transactions. Use prove for induction or bmc with a documented
bound. A cover witness alone does not establish safety.

Keep properties in the test directory. For internal signals, use SystemVerilog
`bind` as in [the divider](../ver/cpu/hd6309_div_formal/divider.sv). Load the
Slang plugin and read the DUT and property module together with
`read_slang --formal`. The pinned OSS CAD Suite includes the plugin. Only
the suite that reads the binding attaches these properties. For a test
using only public ports, a separate top module works with `read -formal -sv`.
Both frontends define `FORMAL` in formal mode if conditional RTL is needed.

The runner visits marked directories in sorted order. `--only` filters by
path substring. `--run` accepts a directory or a single file. SBY runs up to
`--jobs` tasks in parallel per suite (default JTCI_JOBS or 4). Results go to
a fresh temporary directory unless `--output` specifies a dedicated location.
Do not reuse an output directory for concurrent jobs. Each suite has an
sby.log and task directories with status, witnesses and counterexample traces.
A failed or inconclusive suite makes the runner exit nonzero after running
the remaining suites. No matches also returns an error.

- [Memory controllers and refresh](../ver/sdram/formal/README.md)
- [Cache data coherence](../ver/sdram/cache_formal/README.md)
- [HD6309 division](../ver/cpu/hd6309_div_formal/README.md)
- [One-pole audio filter](../ver/sound/pole_formal/README.md)
- [High-pass audio filter](../ver/sound/hipass_formal/README.md)
- [CPS3 sound voices](../../../cores/cps3/ver/sound_formal/README.md)

## CI

Both workflows run `formalunit.sh --install` on pull requests, master pushes
and manual dispatch. The runner calls `devops/formal-tools.sh` to locate or
install the pinned suite. GitHub uploads failure logs and traces for seven
days. Gitea keeps failures on the runner.
