# Generator Output Comparison

`modules/jtframe/devops/gen-compare.sh` runs the jtframe generators at two
commits, for every core, target and debug mode, and compares what they write.
If every generated file is the same, the bitstream inputs and the game files
that reach patrons are the same, and a change needs no compilation or board
test. Use it to prove that a refactor of the Go code changes no output, and to
list what a fix changes.

```bash
source setprj.sh
modules/jtframe/devops/gen-compare.sh tea/master HEAD
modules/jtframe/devops/gen-compare.sh --merge-base tea/jtcores-331
modules/jtframe/devops/gen-compare.sh --cores gng,cps2 --targets mister --no-md5 HEAD~1 HEAD
```

Exit status: 0 identical, 1 differences, 2 usage or tool error, including a
step that fails on both sides and is not in the expected list (see below), a
worker that fails or a step without its exit code.

The script runs from the invoking checkout, so the same version of it checks
both commits. The workers run a copy of it kept in the work folder. The work
folder path may only hold letters, digits and `._/+-`. It needs bash, git, go, setsid,
gawk and the assemblers that `jtframe mra`
calls for firmware (as31, asl, p2bin, opbasm).

## Options

| Option                  | Effect                                                                                                                                                                                      |
|-------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `--merge-base <branch>` | Base is `git merge-base <branch> <head>`; head defaults to `HEAD`                                                                                                                           |
| `--cores a,b,...`       | Cores to run. Default: every core with `cfg/macros.def` in either commit                                                                                                                    |
| `--targets t,...`       | Default: mist sidi sidi128 mister pocket                                                                                                                                                    |
| `--modes dbg,nodbg`     | Default: both                                                                                                                                                                               |
| `--no-mra`              | Skip `jtframe mra`. The `*_header.v` files it writes are then missing from the file lists. In older commits `files syn` and `files sim` fail for the cores that need them                   |
| `--no-md5`              | MRA files without `asm_md5`, so no ROM zip is read                                                                                                                                          |
| `--roms DIR`            | MAME zips. Default `$HOME/.mame/roms`. If it is missing, `--no-md5` is assumed                                                                                                              |
| `--jobs N`              | Parallel generator jobs. Default nproc/2, at most 8                                                                                                                                         |
| `--mra-jobs N`          | Parallel `jtframe mra` jobs, for both sides together. Default 4                                                                                                                             |
| `--work DIR`            | Work folder. Default `/tmp/jtcores-<uid>/gen-compare/<base>-<head>`. It must be empty                                                                                                       |
| `--keep-trees`          | Keep the two worktrees for inspection                                                                                                                                                       |
| `--summary FILE`        | Also write the Markdown summary, cut to 60 KB, to FILE                                                                                                                                      |
| `--no-overrides`        | Leave `SOURCE_DATE_EPOCH` and `JTFRAME_SOURCE_COMMIT` unset (see below)                                                                                                                     |

`gen-compare.sh X X` is the self-check: two worktrees of the same commit must
give the same output.

## What runs

1. **Worktrees.** One detached worktree per side under `<work>/{base,head}/tree`,
   prepared one after the other. Each submodule is cloned with its URL given on
   the git command line, so the repository configuration is not changed, and
   with `--reference` to the same submodule in the invoking checkout, so
   objects are not copied. The script checks that the submodules are clean and
   that `cores/` and `rom/` hold no untracked files. At the end, or on an
   interruption (`SIGINT`, `SIGTERM`), the two trees and their registrations
   in `.git/worktrees` are deleted; other worktrees of the repository are not
   touched. During the MRA and generator phases the script stops at once: the
   workers and their jtframe calls run in their own process group, which is
   killed. During tree preparation, build and compare, the current command
   ends first. With `--keep-trees` the script prints the two
   `rm -rf` commands that remove them later. `git worktree prune` also works,
   but it acts on every stale worktree of the repository.
2. **Build.** `go build` of `jtframe` in each tree. The binary is called
   directly, not through the `bin/jtframe` wrapper, which rebuilds on demand.
3. **MRA phase.** For each core with `cfg/mame2mra.toml`, as the release does:
   `jtframe mra <core> --git --skipROM --nodbg --md5 --path <roms>` (nodbg), and
   `jtframe mra <core> --git --skipROM` (dbg). `.rom` files are not written;
   `asm_md5` holds their MD5. `JTBIN` points to the step folder. It runs first
   because `files syn` lists the `*_header.v` files that it writes. The
   script creates `rom/` first, as `jtframe mra` writes the Pocket copy
   script `rom/cp_<core>.sh` only when that folder exists.
4. **Generator phase.** For each core, target and mode, the steps of `jtcore`
   and `jtsim`:

| Step            | Command (`nd` is `--nodbg` in nodbg mode)                                                                                                           |
|-----------------|-----------------------------------------------------------------------------------------------------------------------------------------------------|
| `cfgstr-<fmt>`  | `cfgstr <core> nd --target=<t> --def JTFRAME_TIMESTAMP=<epoch> --output <fmt>`, every format                                                        |
| `parse-qpf/qsf` | `parse <core> <target>.q{pf,sf} --target=<t> --def JTFRAME_TIMESTAMP=<epoch>`                                                                       |
| `msg`           | `msg <core>`, if `cfg/msg` exists                                                                                                                   |
| `mem`           | `mem <core> --target=<t> nd`, if `cfg/mem.yaml` exists                                                                                              |
| `mmr`           | `mmr <core>`                                                                                                                                        |
| `files-syn`     | `files syn <core> --target=<t>`, which also runs `ucode`                                                                                            |
| `sim` (dbg)     | in one folder: `mem --local`, `mmr`, `files sim --rel --local --macro SIMULATION,VERILATOR`, `cfgstr --output=verilator --def=SIMULATION,VERILATOR` |

   Each command runs under `env -i` with only `PATH`, `HOME`, `LANG`, `TZ=UTC`,
   `JTROOT`, `JTFRAME`, `CORES`, `MODULES` (all pointing to the side's tree),
   `JTBIN`, `JTUTIL` (a folder with a fixed dummy `beta.bin`, never the real
   key) and the two overrides. The script does not source `setprj.sh`.
5. **Leak check.** Nothing may be written outside `cores/` and `rom/` of the
   tree, and generator steps may not write to `JTBIN`. Otherwise the run
   stops with status 2 and lists the paths.
6. **Compare.** Both outputs are normalized and compared file by file.

Every step records its exit code, stdout and stderr (`<step>.rc`,
`<step>.stdout`, `<step>.stderr`), the files written to its working folder,
and the files it writes to the tree, under `tree/<path>`. The files it deletes
from the tree are listed in `tree-deleted.txt`. The tree state
before and after a step comes from `git status --ignored -uall` plus the MD5
of each listed file, so a step that rewrites a file that is already
untracked, ignored or modified (for example `sim-mem` after `mem`, or the
second `jtframe mra` mode) is captured too. After each core, target and mode,
the core folder goes back to its state before the generator phase, without
`git checkout` or `git clean`: new files are deleted, tracked files come from
`HEAD`, and files that were already untracked or modified come from a copy
taken at the start. The worker checks that the state matches afterwards.

Known limit: a step that rewrites a file with the same content leaves the
same MD5, so that file is not captured for the step. The output still
matches, since the file is the same, but if only one side rewrites it the
comparison does not show it.

A failure of the script itself in a worker (a snapshot, a copy, a restore)
makes the worker fail and the run exit with status 2. Before comparing, the
script also checks that every worker finished and that every step it started
left its `<step>.rc`, so output missing on both sides cannot compare equal.

## Reproducible output

Both sides get the same `SOURCE_DATE_EPOCH` (the base commit time) and the same
`JTFRAME_SOURCE_COMMIT` (the base commit), so time and commit cancel out. These
variables are described in [jtframe.md](jtframe.md#environment-and-manuals).

A commit whose jtframe does not read them uses the clock and git. Then, or with
`--no-overrides`, the script applies legacy masks: the commit hashes of both
sides, `JTFRAME_TIMESTAMP` and `DATE` values, the MRA copyright year and the
Pocket date and year become tokens. Two outputs hold the commit in binary
form and cannot be masked: the version in `cfgstr.hex` and the glyphs drawn by
`\C` and `\D` in `cfg/msg`. With `--no-overrides` between different commits,
`cfgstr.hex` differs for every core and `msg*.hex`/`msg*.bin` for the cores
that use those codes.

Masks always applied:

| Mask                 | Reason                                                                                                                                           |
|----------------------|--------------------------------------------------------------------------------------------------------------------------------------------------|
| Tree and work paths  | `$work/<side>/tree` becomes `@JTROOT@`, `$work/<side>` becomes `@WORK@`                                                                          |
| Go log time prefix   | in `*.stderr`                                                                                                                                    |
| as31 temporary files | `jtframe mra` leaves `mra<random>.bin` behind; the file is dropped and its name replaced                                                         |
| Sorted lines         | `*.stderr` and the macro lists of `cfgstr` (every format except `cfgstr`, and `sim-cfgstr`) come from Go map order, which their consumers ignore |

A step that fails on both sides with the same exit code and the same stderr is
listed once in `failed-on-both.txt`; its partial output is dropped, so it is
not compared. In the shared `sim` folder only the files that the step added go,
as listed in `<step>.files`. The summary header gives the count. The steps that
are known to fail are listed in `GC_EXPECTED_FAILS` in `gen-compare-funcs`:
`files sim` on sidi, which has no `cfg/sim.yaml`, and `files syn`
and `files sim` for moo, because `jtframe mmr moo` does not write
`modules/jt05415x/hdl/jt054156_mmr.v` in a fresh tree. With `--no-mra`, in older commits a
`files syn` or `files sim` failure is also expected if its stderr says that a
`*_header.v` file did not match any file (`GC_NO_MRA_STDERR`). Any other step that fails on
both sides is listed in `unexpected-failures.txt` and the summary, and the
script exits with status 2. Update the list when a fix removes a failure.

The leak check also compares `cores/` before and after the generator phase.
Each core restores its own folder, so a file left there was written into the
folder of another core.

## Output

```
<work>/
  base|head/out/<core>/<column>/<mode>/<step>/   raw output; column is a target or mra
  base|head/out/_rom/mra/all/mra/tree/rom/       files jtframe mra writes to $JTROOT/rom
  base|head/steps/<core>.<mra|gen>[.done]        steps a worker started; .done once it ends well
  norm/base|head/                                normalized output
  report/
    summary.md          header, table per core, table per output, totals
    files.txt           one line per differing file: status core column mode step path
    diffs/<core>/<column>-<mode>.diff
    rom-md5.txt         MRA files whose asm_md5 changed
    failed-on-both.txt
    unexpected-failures.txt  steps failing on both sides that are not expected
    nondeterminism.txt  only when base and head are the same commit
```

In the summary table, a cell is `=` or the number of differing files as
`dbg/nodbg`. The second table groups the differing files by step and file name,
with the core name replaced by `<core>`, and counts the cores where they differ.
Start from that table to see what a change touched, then read the diffs.

## Runtime and disk

Measured on a 16-thread host with `--jobs 8 --mra-jobs 4`, 97 cores, six targets,
both modes:

| Phase                     | Wall time                                                  |
|---------------------------|------------------------------------------------------------|
| Worktrees with submodules | 23 s for both                                              |
| Build                     | 1 s                                                        |
| MRA                       | 156-228 s with `asm_md5`, 58 s with `--no-md5`             |
| Generators                | 74-99 s; 188 s with content hashes, host shared            |
| Compare and report        | 25 s without differences, 110-160 s with 3,600 differences |
| Total                     | 5-9 min for a clean comparison with `asm_md5`              |

The MRA phase with `asm_md5` reads the ROM zips of every set from the NAS;
`cps2` alone takes about two minutes. The work folder peaks at 6 GB with both
trees, and keeps about 2 GB of output and report after they are removed. Each
side runs about 20,000 jtframe commands and captures about 100,000 files.

## Tests

`modules/jtframe/devops/gen-compare-test.sh` checks the normalization,
comparison and report functions on fixture folders, and runs a worker with a
fake jtframe that rewrites untracked, ignored and modified files, and one
whose capture fails, in a few seconds. `gen-compare-test.sh --integration`
also runs a two-core self-check, which must exit with 0, and compares
`b9dc4a824` with `HEAD` for the same cores, which must exit with 1 and list
their `files.qip` (that commit wrote duplicate entries).
