# Microcode Generator (`jtframe ucode`)

`jtframe ucode <module> [variation]` reads `modules/<module>/ucode/<variation>.yaml`
and writes:

File              | Contents
------------------|------------------------------------------------------------------------
`<name>.uc`       | ROM image, one binary word per microcode step (`$readmemb`)
`<name>.vh`       | ROM, field decode (`<field>_sel` or one-bit wires) and the jsr case
`<name>_param.vh` | Field values (`VALUE_FIELD`) and procedure entry points (`<PROC>_SEQA`)
`<name>_dec.vh`   | Only with the extensions below: decode, mode and counter functions
`<name>.lst`      | Listing, with `--list`

Flags: `--report` prints the cycle table, `--list` writes the listing,
`--gtkwave` writes GTKWave translation files and `--output` sets the prefix.
The command exits with a non-zero status when generation fails.

## Basic schema

```yaml
config:
  entry_len: 16       # steps per microcode entry
  entries: 256        # number of entries
  cycle_factor: 4     # steps per CPU cycle
  bus_error: berr     # procedure copied into unused entries
  implicit: true      # undefined ${vars} in op chunks expand to nothing
  auto: { min: 256, max: 510 }  # automatic procedure placement
ops:
  - { name: LDA, op: 0xA9, cycles: 2, ctl: { addr: imm } }
ucode:
  - mnemo: [ LDA ]            # chunk for ops
    seq:
      - ${addr}_jsr, inc_pc   # one line = one step. Blank lines are idle steps
      - ni
  - name: imm                 # procedure
    start: 0xab
    seq:
      - fetch, ret_jsr
```

Each token on a line is a control signal. `value_field` tokens share one
multi-bit field (`field_sel`). `<proc>_jsr` calls a procedure and `ret_jsr`
returns. A path ends with `ni` or `halt`. Without the extensions, the tool pads
idle steps at the start of each op to match `cycles × cycle_factor`, and
`--report` lists the mismatches.

## Extensions

All extensions are opt-in. A YAML that uses none of them produces the same
outputs as before. Using any of them (or `strict`) replaces the legacy cycle
report with the path checker described below, and writes `<name>_dec.vh`,
which always declares `UCODE_AW`, `UCODE_DW` and `JSR_DEPTH`. The example in
`src/jtframe/ucode/testdata/demo/ucode/demo.yaml` uses all of them.

With extensions, one line may not carry two values of the same field (such
as `shr_alu, add_alu`): the encoder would OR them into a third value.

Token names allow a single `_`. A procedure such as `src_r` cannot be called
as `src_r_jsr`, so it is only reachable through a dynamic jump.

### Sparse steps

```yaml
  - mnemo: [ JPC ]
    seq: { 3: "cc_if, jpt_jsr", 4: fetch_bus, 15: ni }   # 16 steps
  - name: jpt
    cycles: 4
    seq: { len: 16, 4: fetch_bus, 15: ni }               # len is optional
```

`seq` may be a map from step number (from 0) to tokens, written as a string
(`"a, b"`) or a list (`[ a, b ]`). Steps that are not listed are idle. The
length is `len`, or the last step + 1. This works in ops, procedures and
templates and is expanded before anything else, so checks and outputs are the
same as with the equivalent list. A step number may appear only once, and step
numbers take no leading zeros (YAML reads `017` as octal 15). In the map form,
tokens such as `yes`, `no`, `on` or `y` must be quoted: YAML reads them as
booleans, which is an error. In the list form they are caught as undeclared
tokens when fields are declared.

### Packed layout

```yaml
config:
  layout: packed     # default: entries (entry_len steps per entry). Needs strict
  rom_aw: 13         # optional: fixed microcode address width
```

In packed mode `entry_len`, `entries` and `auto` are optional: they only shape
the tool's internal layout. By default `entry_len` is the longest `seq`,
`entries` the smallest power of two that holds every op, procedure and the
`bus_error` copy, and `auto` covers all entries. If given, `entry_len` limits
the length of any op or procedure.

By default every entry takes `entry_len` steps of ROM. With `layout: packed`
each op entry and each procedure takes only its own length (up to its last
non-idle step), contiguously and in entry order, and the `bus_error` procedure
is stored once. All ops must use `match` patterns. Every generated address is
then absolute: `<func>_ua(ir)` (the entry-index function `<func>(ir)` is not
generated), `<jump>_ua(ir)`, the `jsr_ua` case and every `<PROC>_SEQA`.
Unmatched words and `<SEL>_NONE` modes go to the error procedure, which gets
`BERR_SEQA` (named after the `bus_error` procedure) in packed mode.

Packing keeps each block up to its last non-idle step, which is only safe when
no path can run past it: `layout: packed` therefore requires `strict: true`, so
that every path check is fatal.

`_dec.vh` exports `UCODE_WORDS`, the number of words in the `.uc` file, and
`UCODE_AW` is the smallest width that holds it, so `UCODE_AW` and the
`*_SEQA` widths change as the microcode grows. Set `rom_aw` to fix them: it
becomes `UCODE_AW` and the width of every address, and more words than it holds
is an error. Size the ROM with them. A
`2**UCODE_AW`-deep RAM loaded from the `.uc` leaves the words above
`UCODE_WORDS` unused (iverilog warns that the file is shorter). The
sequencer is unchanged: `uaddr+1` inside a block, `jsr_ua` for jumps and calls,
and an absolute return address in `jsr_ret`. A procedure reached by a jsr that
never returns, such as a shared multiply tail ending in `ni`, works as a goto
and uses no return level. `--list` writes the packed listing. Cycle and bus
checks do not depend on the layout.

### Declared fields

```yaml
config:
  fields:
    - { name: alu, values: [ add, shr, sub ], width: 4 }  # width optional
    - { name: bus, values: [ fetch, rd, wr ], width: 3 }
    - { name: jsr, width: 4 }   # values optional (automatic)
    - { name: if,  width: 2 }   # values optional: the conds
    - { name: cnt, width: 2 }   # rep.field: values optional, the rep.load keys
  flags: [ dlatch ]             # one-bit signals
```

Without declarations the microcode word follows the tokens in use: a field
grows or collapses into a one-bit wire as microcode changes, and a typo becomes
a new signal. With `fields` or `flags`, the word layout comes from the YAML:

- Every declared value gets `localparam <VALUE>_<FIELD>` in `_param.vh`, in
  declared order (value 0 means none), used or not, and `<FIELD>_W` gives each
  field's width. A field never collapses to a one-bit wire.
- `width` defaults to the smallest width that holds the values; more values than
  `2^width - 1` is an error. Declare widths to keep the RTL interface fixed.
- Automatic values, appended to the declared ones (repeats skipped): the rep
  field gets the `rep.load` keys, sorted alphabetically; `if` gets the conds in
  order; `jsr` gets `ret`, the dynamic jumps in order and every procedure called
  by a `<proc>_jsr` token, sorted. Declared `jsr` values must be `ret`, a jump or
  a procedure, and declared `if` values must be conditions.
- Automatic flags, after the declared ones: the end tokens, then `rep.begin`,
  then `rep.end`. Automatic fields and flags exist even before any microcode
  uses them.
- Every microcode token, and every bus token in `config`, must be a declared
  flag or `<value>_<field>` with a declared value. Anything else is an error.
  Strict mode requires `fields` or `flags`, so it never has implicit signals.
- Names are Verilog identifiers: a letter, then letters or digits, no `_`.
  Flags cannot be Verilog keywords, `uaddr` or the `decode.ir` signal. Field
  names cannot be `w`, `seqa`, `depth`, `aw`, `dw`, `ncond`, `align`, a mode
  selector, a mode or a condition, because the generated names would clash.
- Layout: declared flags, automatic flags, declared fields in order, then the
  automatic fields that were not declared (rep field, `if`, `jsr`). Adding a
  flag or a field shifts everything after it and changes `UCODE_DW`. That is
  harmless because the RTL uses names only, never bit positions.

Generated: `<name>.vh` declares and drives every field and flag
(`wire [W-1:0] <field>_sel = ucode_data[...]`, `wire <flag> = ...`), so the RTL
does not declare them. `<name>_fields.vh` holds the same declarations for
datapath modules: each takes a single `ucode_data` input port, includes
`<name>_param.vh` and `<name>_fields.vh`, and needs no per-field ports. The port
width comes from a module parameter (UCODE_DW is a localparam of `_dec.vh`).
In extension mode `_param.vh` ends with a newline.

### Pattern decode

```yaml
ops:
  - { name: ADD, match: "--00 0001 ---- ----", cycles: { r: 4, im: 7 } }
  - { name: XOP, match: "1100 0001 ---- ----", cycles: 3 }
config:
  decode:
    func: ucode_entry   # generated function name (default)
    ir: ir              # signal passed to dynamic jump functions (default)
    default: berr       # procedure for unmatched words (default: bus_error)
    exclusive: false    # true rejects every overlap
```

`match` replaces `op`/`mask`. Characters are `0`, `1` and `-` (`x`, `?` also
mean "don't care"); spaces and `_` are ignored. All patterns must have the same
width, and `entries` must be a power of two. The tool gives each pattern op the
first free entry that no `op:` op or fixed procedure uses. Two patterns that
share words are an error, unless one is strictly more specific than the other:
then the specific one wins. The casez items in `_dec.vh` are sorted by the
number of fixed bits.

Unmatched words go to the error entry: the entry of `decode.default`, or the
first entry filled with the `bus_error` procedure. The tool fails when there is
no such entry (no `bus_error` and no `decode.default`, a missing procedure, or
no free entry left for the `bus_error` copy).

Generated:

```verilog
function [EW-1:0] ucode_entry(input [W-1:0] ir_word);    // entry index
function [AW-1:0] ucode_entry_ua(input [W-1:0] ir_word); // entry × entry_len
```

### Dynamic addressing-mode jumps

```yaml
config:
  modes:
    - name: amode               # selector: first matching rule wins
      sel:
        - { mode: r,  match: "10-- ---- ---- ----" }
        - { mode: im, match: "00-- ---- 0000 ----" }
        - { mode: ir, match: "00-- ---- ---- ----" }
  jumps:
    - { name: src, modes: amode, procs: { r: src_r, im: src_im, ir: src_ir } }
ops:
  - { name: ADD, match: "--00 0001 ---- ----", cycles: { r: 4, im: 7, ir: 8 } }
```

`src_jsr` in the microcode calls the procedure of the mode that `amode`
selects from the instruction word at run time. Mode names must be unique across
selectors, and a jump cannot share its name with a procedure. An op with
dynamic jumps declares `cycles` as a map of modes. The checker walks the op
once per declared mode and resolves every dynamic jump on its path to that
mode's procedure. It also checks that the declared modes are exactly those that
the op's words select. That needs a pattern of at most 20 bits: in strict mode,
a mode map on an `op:` op or on a wider pattern is an error.

Generated: `localparam <SEL>_W` (the selector width), `<SEL>_<MODE>` plus `<SEL>_NONE` for words that match no
rule, `function <sel>_sel(ir_word)` and `function [AW-1:0] <jump>_ua(ir_word)`.
`<SEL>_NONE` and modes without a procedure give the error entry. The jsr case
in `<name>.vh` gets `SRC_JSR: jsr_ua = src_ua(ir)`, so `<name>_dec.vh` must be
included before `<name>.vh`, and the `ir` signal must exist.

### Conditional jumps

```yaml
config:
  conds:
    - { name: cc,   alt: taken, else: not_taken }  # path labels for true/false
    - { name: dz,   alt: div_zero }                # false adds no label
ucode:
  - mnemo: [ JPC ]
    seq:
      - cc_if, jpt_jsr      # jump to jpt if cc is true, else fall through
```

A `<cond>_if` token gates the jsr (or `ret_jsr`) on the same line. Targets are
procedures, as for any jsr. The `if` field selects the condition:

```verilog
wire [UCODE_NCOND-1:0] ucode_conds;           // RTL, one assign per condition
assign ucode_conds[COND_CC] = cc_true;
assign ucode_conds[COND_DZ] = dz_flag;
// generated in <name>.vh:
wire cond_ok = ucode_cond(if_sel, ucode_conds);  // 1 when the line has no condition
// ... JPT_JSR: begin jsr_en=cond_ok; ...
```

The RTL writes `ucode_conds` once, before including `<name>.vh`, assigning each
bit by its `COND_<NAME>` index from `_dec.vh`. Do not build it with a
concatenation: reordering the conds in the YAML would silently swap the bits. New microcode
that uses existing conditions needs no RTL change.

The checker forks at each conditional line (at most 256 paths per op) and
labels each path with the set of labels it took, sorted and joined by `+`, such
as `taken` or `div_zero`. The labels follow the `condition` column of the Zilog
cycle table (`taken`, `not_taken`, `div_zero`, `mult_zero`, ...). Costs can be
declared per label, also under a mode:

```yaml
  - { name: JPC, match: "...", cycles: { not_taken: 4, taken: 5 } }
  - { name: JP,  match: "...", cycles: { ir: { not_taken: 7, taken: 10 }, da: 7 } }
```

A plain integer means that every path costs the same. In strict mode every
reachable (mode, label) path must be declared, and a declared label that no path
reaches is an error. Bus and rep checks run on every path, and every terminal
path enters the boundary check.

### Rep loops

```yaml
config:
  rep:
    begin: rpt          # token on the first step of the block
    end: loop           # token on the last step
    field: cnt          # field that loads the counter
    width: 5            # width of the constants (required in strict mode)
    load: { k16: 16, opnd: operand, opns: operand1 }
    zero: zero          # optional condition that is true when the count is zero
ops:
  - { name: SRA,  match: "...", cycles: 13, iter: 3 }  # 13 + 3n cycles
  - { name: MULT, match: "...", cycles: 70 }           # constant count
```

`k16_cnt` loads 16, `opnd_cnt` and `opns_cnt` load a run-time operand n. The
block runs `count` times: at the `loop` step the RTL decrements the counter and
jumps back to the `rpt` step while the result is not zero. The RTL latches the
`rpt` step address. Blocks cannot nest or span entries.

The checker unrolls the loop. With a constant count it compares the whole cost
with `cycles`. With an operand count it walks the path for several counts and
requires the cost to be `fixed + n × iter`, compared with `cycles` and `iter`.
For n=0 there are two options:

- `operand1`: the RTL loads max(n,1), so n=0 takes as long as n=1 (the Zilog
  shifts). The checker walks n=1..3.
- `operand` with `rep.zero`: the microcode tests the zero condition, for
  example `zero_if, skip_jsr` to jump over the block. The checker walks
  n=0..3, evaluating that condition from the counter (no path label), so the
  n=0 path must also cost `fixed`. Without `rep.zero`, an `operand` load is
  walked for n=1..3 and n=0 is left to the RTL.

Generated: `localparam <FIELD>_VAL_W` (from `rep.width`, or the smallest width
that holds the constants), `<field>_const(sel)`, `<FIELD>_VAL_W` bits wide,
returns the constant of each load value (zero for operand loads), and
`<field>_max1(sel)` is 1 for `operand1` loads. A constant that does not fit in
`rep.width` is an error.

### Bus-lane check

```yaml
config:
  bus:
    start: [ fetch_bus, rd_bus, wr_bus ]  # tokens that start a transaction
    read:  [ fetch_bus, rd_bus ]          # transactions that capture data
    use:   [ dlatch, ni ]                 # tokens that consume captured data
    length: 12                            # steps per transaction
    capture: 9                            # offset of the capture step
    align: 4                              # default: cycle_factor
    steps: { wait: 5 }                    # optional named steps for every kind
    kinds:                                # optional per-token length, capture, steps
      ack_bus: { length: 40, capture: 25, steps: { wait: 9 } }
```

`_dec.vh` exports the bus timing so the RTL bus lane needs no copies of these
numbers: `BUS_ALIGN`, and for every start token `BUS_<KIND>_LEN`,
`BUS_<KIND>_CAP` and `BUS_<KIND>_<STEP>`. `<KIND>` is the token without its
field suffix (`ack_bus` gives `ACK`); two tokens with the same kind are an
error. Named steps count from the transaction's first step and must be below
its length.

Along every path, including jsr calls, mode procedures, conditional paths and
loop iterations, the checker rejects a transaction that starts while the
previous one is in flight (its kind's `length`, or `bus.length`), and a use of data at or before the
capture step of the latest read before it (data is usable from `capture+1`,
with the capture of that read's kind).
Within an instruction, every start must fall on a step that is a multiple of
`align`, counting from the op entry. Entry procedures are checked like ops:
those that no jsr calls (reset, interrupt entries), and those marked
`entry: true` because the RTL also enters them directly. Every terminal path of
an op or entry procedure must cost a multiple of `align`. A path that ends with an end token may
be followed by any other, so the checker also compares what each terminal path
leaves in flight with how early every entry path starts a transaction or uses
data that it has not read itself.

### Microcode ROM outside the core

`config.rom: external` (or `dict`, below) removes `ucode_rom`, `$readmemb` and the `ucode_data`
assign from `<name>.vh`, leaving `wire [DW-1:0] ucode_data`. The RTL drives it
from a ROM instance, for example one `jtframe_dual_ram_cen` shared by two CPUs:

```verilog
jtframe_dual_ram_cen #(.DW(UCODE_DW),.AW(UCODE_AW),.SYNFILE("<name>.uc"),.ASCII_BIN(1)) u_ucode(...);
```

The `.uc` file loads as is. A synchronous BRAM returns data one clock after
the address, so the RTL must present the next microcode address
combinationally (`<func>_ua(ir)` and `jsr_ua` are combinational functions).

### Dictionary ROM

```yaml
config:
  rom: dict          # an external ROM of indices plus a decoding function
```

Microcode usually has few distinct control words. With `rom: dict` the tool
collects them into a dictionary (index 0 is the all-idle word), and `<name>.uc`
holds `UCODE_WORDS` indices of `UCODE_IW = clog2(UCODE_NDICT)` bits instead of
full words. `<name>_dict.vh` declares `function [UCODE_DW-1:0]
<p>_dict(input [UCODE_IW-1:0] dict_idx)`, a plain case statement that synthesis
builds in logic, where `<p>` is the output name as a lower-case identifier.
`_dec.vh` adds `UCODE_NDICT` and `UCODE_IW`; `_cfg.vh` adds `<P>_UCODE_NDICT` and
`<P>_UCODE_IW`. Everything else (`<name>.vh`, `_fields.vh`, `_param.vh`, the
field layout) is the same as with `rom: external`, so only the ROM instance
changes: the index ROM feeds a separate decoder entity.

```verilog
`include "z8002_cfg.vh"
module jtz8000_ucode #(parameter AW=`Z8002_UCODE_AW, IW=`Z8002_UCODE_IW, DW=`Z8002_UCODE_DW)(...);
jtframe_dual_ram_cen #(.DW(IW),.AW(AW),.SYNFILE("z8002.uc"),.ASCII_BIN(1)) u_rom(..., .q0(idx0));
jtz8000_udict u_dict0(.idx(idx0), .word(q0));   // the full control word, as before
endmodule

// keep the dictionary in logic
(* altera_attribute = "-name AUTO_ROM_RECOGNITION OFF" *)
module jtz8000_udict #(parameter IW=`Z8002_UCODE_IW, DW=`Z8002_UCODE_DW)(
    input [IW-1:0] idx, output [DW-1:0] word );
`include "z8002_param.vh"
`include "z8002_dec.vh"
`include "z8002_dict.vh"
assign word = z8002_dict(idx);
endmodule
```

Put the decode in its own entity with ROM recognition turned off
(`AUTO_ROM_RECOGNITION OFF` on Quartus, or the equivalent attribute
elsewhere). Called directly inside the ROM module, the case statement can be
inferred as a second block RAM, which adds a block RAM read to the one-clock
microcode address loop. `modules/jtz8000/hdl/jtz8000_ucode.v` (`jtz8000_udict`)
is a working example. When the sequencer allows a pipeline stage, the
dictionary output can also be registered to shorten that path.

It works with both layouts. `-l` and `--report` print the dictionary size.

### Strict mode and cost declarations

```yaml
config:
  strict: true
  jsr_depth: 1        # return levels in the RTL (default 1, one jsr_ret)
  end: [ ni, halt ]   # path end tokens (default)
```

Strict mode never pads and cannot be combined with `ignore_cycles`. Every op
and every procedure must declare its cost. Ops use `cycles` (an integer, or a
map of modes and/or path labels) plus `iter` for operand loops. Procedures may
use `steps` instead (raw microcode steps, for costs that are not whole cycles),
but not both. Any cost mismatch, check error or op without microcode prints a
sorted report (op, mode, path, expected and actual steps) and fails the
command without writing `.uc`, `.vh`, `_param.vh` or `_dec.vh` (stale copies
are removed).

Without `strict`, ops with plain integer cycles and no extended features in
their path keep the legacy padding. The rest are checked and mismatches are
warnings. Configured tokens that never appear, and `rpt` without `loop` in the
same entry, are reported as warnings.

Line rules: an end token (`ni`, `halt`) cannot share its line with a jsr or a
condition, and the `rep.zero` test cannot share its line with the counter load.
In strict mode an `operand` load needs `rep.zero` (or use `operand1`). Any error
in extension mode removes the outputs at the `--output` prefix.

Return storage: the checker simulates the RTL's `JSR_DEPTH`-entry return
stack. A jsr pushes its return address, dropping the oldest one when the stack
is full, and `ret_jsr` pops. A path is rejected only when a ret would not go
back to its logical caller. A jsr that never returns (a goto chain across
entries) therefore costs nothing, so long chained sequences work with the
generated single `jsr_ret` (`jsr_depth: 1`). Stack contents are don't-care when
an op or entry procedure starts. A depth above 1 needs RTL support.

Other conventions: one step per microcode line, and the jsr and ret steps
count. `ret_jsr` at the top of an op is an error, and a path may not run past
the end of its entry. Branches hidden in the RTL are not visible to the
checker: make them conditional jumps.

## Parameter defaults for module headers

In extension mode the tool also writes `<name>_cfg.vh`, an include-guarded file
of `define values for module parameter defaults. Localparams from `_dec.vh` only
exist inside a module body, so a port list cannot use them. The prefix is the
output name in upper case (non-alphanumeric characters become `_`, and a
leading digit gets `UC`), so two CPUs in one core do not clash:

```verilog
`include "z8002_cfg.vh"
module jtz8000_ucode #(parameter AW=`Z8002_UCODE_AW, DW=`Z8002_UCODE_DW,
                                 WORDS=`Z8002_UCODE_WORDS)(
    input           clk,
    input  [AW-1:0] addr,
    output [DW-1:0] data
);
```

Defined: `<P>_UCODE_AW`, `<P>_UCODE_DW`, `<P>_UCODE_WORDS`, `<P>_JSR_DEPTH`,
`<P>_IR_W` (the instruction word width, with pattern decode) and `<P>_NCOND`
(the `ucode_conds` width, with conditions). Use them instead of hand-written
numbers, which drift when the microcode changes.

## Notes for the RTL

- With `rom: external`, `<name>.vh` declares `wire ucode_data`. A control
  module that receives the ROM data as a port must name that port differently
  and assign it: `assign ucode_data = ucode_q;`.
- `UCODE_AW`, `UCODE_DW` and the other localparams exist only inside the
  module body that includes `_dec.vh`, so port widths must come from module
  parameters that the top level passes in.
- Reset convention: the reset procedure's declared cost includes the first
  instruction fetch (IF1) of the first instruction.
