# jtz8000 tests

Test environment for the jtz8000 Z8002 core (jotego/jtcores#272). Three
benches share one generator and one test-bench body:

| bench      | folder       | checks                                                                     |
|------------|--------------|----------------------------------------------------------------------------|
| functional | `func/`      | registers, flags and memory after every instruction (`tests.yaml`)         |
| timing     | `../timing/` | clock count of every row of `zilog_cycles.csv` (`cases.yaml`)              |
| bus        | `bus/`       | bus transactions and edges, with and without WAIT (`cases.yaml`)           |
| wrappers   | `wrap/`      | the functional suite through `jtz8000` and `jtz8000_dual` with slow memory |
| self-test  | `selftest/`  | `stub/negative.sh`: injected defects must fail the benches                 |

All are simunit folders (`.simunit`, `gather.f`, `init.go`), so
`simunit-all.sh` runs them; the functional bench runs three variants
(`FUNC_WAIT=0`, `FUNC_WAIT=1`, `TIGHT_DIN`) and the wrapper bench two
(`JTZ_WRAP`, `JTZ_DUAL`). `sim.sh` is the interactive entry point. The
interface the benches rely on is in `../CONTRACT.md`.

## Layout

```
modules/jtz8000/
  testgen/                 jtz8000test: tests.yaml/cases.yaml -> gen/ data (Go)
  ver/z8002/
    tests.yaml             functional tests, one per form or instruction
    sim.sh                 entry point for the three benches
    inc/jtz8000_tb.vh      shared bench body: clocks, memory, core, bus observer
    stub/jtz8000_stub.v    behavioural stub for bench self-tests (not a CPU)
    func/                  functional bench (test.v)
    bus/                   bus bench (test.v)
  ver/timing/
    zilog_cycles.csv       Zilog cycle oracle (Phase 3a)
    cases.yaml             one program per oracle row
    test.v                 timing bench
```

## Running

Source `setprj.sh` from the repository root, then from `ver/z8002`:

```
./sim.sh                    # functional suite
./sim.sh ld_r_im add_r_r    # some tests
./sim.sh --show             # test names, group and status
./sim.sh --summary          # done/todo per group, form coverage
./sim.sh --timing           # timing bench
./sim.sh --bus              # bus bench
./sim.sh --all              # the three benches
./stub/negative.sh          # bench self-test against the stub
./sim.sh --dump ld_r_im     # with test.lxt
./stub/negative.sh          # defects injected in the stub must fail the benches
```

Or through simunit: `simunit.sh --run modules/jtz8000/ver/z8002/func`, and
`simunit-all.sh --only jtz8000`.

Every bench prints one line per test or entry:

| word   | meaning                                                                               |
|--------|---------------------------------------------------------------------------------------|
| `ok`   | done and passing                                                                      |
| `FAIL` | done and failing: the run fails                                                       |
| `todo` | marked todo and not passing (normally: the CPU halted on an opcode without microcode) |
| `XOK`  | marked todo but passing: change its status to done                                    |

A run prints `PASS` only when nothing reports `FAIL`. Under simunit (and
`sim.sh --strict`) an `XOK` fails too, so the status in `tests.yaml` must
follow the RTL; `sim.sh` defines `ALLOW_XOK` by default for local work.
A `todo` line gives the reason (normally the halt on an opcode without
microcode).

The benches need the RTL (`modules/jtz8000/hdl/jtz8000_core.v`) and one
microcode YAML in `modules/jtz8000/ucode`. `jtz8000test prepare` runs
`jtframe ucode` into `gen/` (the benches size their ROM model from
`Z8002_UCODE_AW/DW/WORDS` in the generated `z8002_cfg.vh`) and copies
`z8002.uc` to the simulation folder.

## Interface used

See `../CONTRACT.md`. The benches instantiate `jtz8000_core` with their own
microcode ROM (read every clock, as `jtz8000_ucode` does), or the wrappers in
`wrap/`. `cen` runs at one step every two clocks (`CEN_DIV`, at least 2). The
memory is a 64 kB big-endian array; `din` follows `addr` one clock later, or
only during the capture step with `TIGHT_DIN` (always on in the bus bench).
The NVI acknowledge reads the identifier `A5C3h`. Reset is held for 6
T-states. Only iverilog is used (as simunit does); the benches use timing
controls, so Verilator would need `--timing`.

Memory map: reset FCW at 0002h (4000h: system mode, flags clear), reset PC at
0004h (1000h for the functional tests, 8000h for the timing/bus programs),
NVI vector at PSAP+18h/1Ah, data at 2000h-7FFFh, stack below F000h. A write to
FFF0h raises NVI and a write to FFF2h clears it.

## tests.yaml

```yaml
add_r_im:                         # test name
  group: arith                    # load stack arith logic bit shift control system
  status: done                    # done or todo (default todo)
  forms: [ "add %rw3,%#w1" ]      # forms.tsv forms; "mnemonic/form" when shared
  note: free text
  mem:                            # optional initial memory
    - { from: 0x2000, data: "1234 5678" }   # words (big-endian) or bytes "12 34"
  test:
    - { asm: "ld r3,#1000h",  check: "r3=1000h" }
    - { asm: "add r3,#0234h", check: "r3=1234h" }
    - { asm: "add r3,#0EDCCh",check: "r3=0, c=1, z=1" }
```

`asm` is one ASL source line (Z8002, `supmode on`, hex written `0CEh`). A line
may start with a label (`loop: add r0,#2`). `check` names:

| name                                               | value                                              |
|----------------------------------------------------|----------------------------------------------------|
| `r0`-`r15`, `rh0`-`rh7`, `rl0`-`rl7`, `rr0`-`rr14` | register, byte register, register pair             |
| `c z s v p d h`                                    | flags (`p` and `v` are the same bit)               |
| `fcw`, `psap`                                      | whole FCW (defined bits) and PSAP                  |
| `[a]`, `b[a]`, `l[a]`                              | memory word, byte, long, checked once on this line |

Values: `1234h`, `0x1234`, `$1234`, decimal, negative decimal, an assembler
label, or `x` to stop checking.

The expected state is sticky: once named, a register or flag is checked after
every later instruction, in file order. Flags start known and clear. So a line
without a check still verifies that nothing changed, and every flag an
instruction changes must be written on its line. Use `x` for undefined flags,
and to drop values before a branch that makes file order differ from execution
order.

Other line fields:

- `skip: true`: the line must never run (fall-through after a taken branch).
- `times: n`: the line runs n times; its check applies on the last run.
  Checks are applied in file order, so code that runs out of file order
  (handlers, backward branch targets) must drop (`x`) the values that differ.
  `times: -1`: any number of times, no check (wait loops).
- `halt: true`, with `expect: halt` on the test: the CPU must halt on this
  line (an opcode without microcode).

Test fields for interrupts: `nvi: <label>` writes the NVI vector, `psap:` where
the PSA is (default 0), `nvi_fcw:` the handler FCW (default 4000h), `nvi_id:`
the identifier (default A5C3h).

The generator appends `done: jr done`. A test ends when the CPU reaches
`done`. Every instruction line must have run its number of times.

## Adding a test

1. Add an entry to `tests.yaml`, with `forms:` naming the forms it covers.
   Use only the first instructions (LD, LDB #, ADD, JP, JR) for setup, so the
   test only depends on the instruction under test. The generator checks
   that some instruction of the test matches the opcode of every declared
   form (`testgen/handlers.tsv`), and that every CALL, CALR, RET, IRET,
   PUSH and POP line gives the new stack pointer in its check.
2. Take expected values from the Zilog manual (chapter 6.7). For subtle cases
   cross-check MAME's `z8000ops.hxx` and say so in `note:`.
3. `./sim.sh --summary` must show no form without a test.
4. When the microcode for the instruction lands, set `status: done`. The
   timing and bus entries of its forms become done too.

`go test ./...` in `testgen` checks the parsers, the oracle, the negative
controls of the generator and that `tests.yaml` and `cases.yaml` cover every
form and every oracle row.

## TODO mechanism

`status: todo` marks a test whose instruction has no microcode yet. The
microcode sends unknown opcodes to the error procedure (`sim_halted`), so a
todo test normally stops there and is reported as `todo`. The timing and bus
entries take their status from the forms: an entry is done when one of the
done tests in `tests.yaml` lists its form. `./sim.sh --summary` prints the
counts; the suite is the to-do list for the remaining microcode.
