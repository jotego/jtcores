# Z8002 cycle oracle

`zilog_cycles.csv` lists the official Zilog clock counts for every Z8002 instruction
form that Pole Position runs. It is the timing reference for the jtz8000 tests
(issue jotego/jtcores#272).

## Sources

- **refman**: Zilog *Z8000 CPU User's Reference Manual* (1982),
  `/gdrive/jotego/arcade/components/datasheets.chipdb.org/Zilog/Z8000/Z8000_CPUrefMan_1982.pdf`
- **datasheet**: Z8001/Z8002 CPU datasheet,
  `/gdrive/jotego/arcade/components/datasheets.chipdb.org/Zilog/Z8000/z8001_cpu.pdf`

How the values were taken:

- Instruction timing comes from appendix C of the reference manual (PDF 274-282)
  and uses the NS (non-segmented, Z8002) column.
- Wherever a row needed more, the chapter 6.7 instruction page was checked too.
- Every value was read from a rendered page. None was taken from MAME or from memory.
- Copies of the cited pages are in `/nobackup/tasks/jtcores-272/artifacts/zilog-pages/`.

Page numbering:

- `pdf_page` and every `pNNN` in a note are PDF page numbers.
- For the reference manual, the printed page is PDF page − 9. Appendix C, for
  example, is printed pages 265-273.
- The `source` column says which document the page belongs to.

## Columns

| column                                  | meaning                                                                                                                                                                                                                                                 |
|-----------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| mnemonic, operands                      | Zilog mnemonic and operand syntax                                                                                                                                                                                                                       |
| mode                                    | addressing mode that sets the timing: R, IM, IR, DA, X, BA, BX, RA or none. Bit, INC/DEC and CP-immediate forms use the mode of the memory or register operand. PUSH and POP are listed as R because appendix C tabulates them by the non-stack operand |
| size                                    | b, w or l. MULT, DIV and EXTS are `w`, the word form, even though their destination is a long register                                                                                                                                                  |
| condition                               | `-` is the unconditional timing. `taken`/`not_taken` are for JP, JR, RET and DJNZ. `div_zero`, `overflow_case3` and `overflow_case4` are the DIV special cases. `mult_zero` is MULT with a zero multiplier                                              |
| cycles_fixed, cycles_per_iter, iter_var | total = cycles_fixed + cycles_per_iter × iter_var. For LDM, `n` is the register count (1..16). For the static shifts, `max(n,1)` uses the shift count: a count of 0 takes as long as 1 (note 1 on p194, p196, p198)                                     |
| pdf_page, source                        | where the number was read                                                                                                                                                                                                                               |
| mame_mnemonic, mame_form                | key into `forms.tsv`, in MAME disassembler notation (`-` for the special rows)                                                                                                                                                                          |
| mame_cycles                             | the value in MAME's `z8000tbl.hxx`, as recorded in forms.tsv (`-` for the special rows)                                                                                                                                                                 |
| note                                    | cross-checks, derivations and assumptions                                                                                                                                                                                                               |

Each form has exactly one base timing. That is either one `-` row, or a complete
`taken`/`not_taken` pair. Special-case rows are added on top of a `-` row.

### DIV

| case                                   | cycles | basis                                                                                                                                                      |
|----------------------------------------|--------|------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 1                                      | 107    | appendix C, and the table on p99                                                                                                                           |
| 2, divisor zero                        | 13     | DERIVED: 107 − 94, from note 2 on p100                                                                                                                     |
| 3, quotient outside the 17-bit range   | 25     | DERIVED: 107 − 82, from the "overflow conditions" in note 2 on p100                                                                                        |
| 4, quotient fits in 17 bits but not 16 | 107    | ASSUMED. p98 says this case still produces a quotient and remainder, so the shortened overflow path is taken to apply to case 3 only. This is an inference |

### Special rows

- `NVI_ACK` = 10 clocks. This is the acknowledge machine cycle: T1, T2, 5 automatic
  TWA, T3, T4, T5, with no extra waits. The identifier is sampled in T3, after the
  last wait.
  - Sources: datasheet PDF 25 (Fig. 14) and refman PDF 245 (Fig. 9-6).
  - The refman text calls the transaction "eight clock cycles long at a minimum".
    That figure does not match the clocks drawn in the figure. The CSV uses the
    10 drawn clocks.
- `RESET` = 9 clocks, from RESET going high to the first IF1:
  - 3 idle clocks
  - FCW read at 0002 (3 clocks)
  - PC read at 0004 (3 clocks)

  Sources: datasheet PDF 29 (text) and PDF 30 (Fig. 19). RESET must be held low for
  at least 5 clocks. Reset also disables refresh.

## NVI entry sequence

1. NVI (and VI, NMI, SEGT) is sampled at the end of T2 of the last machine cycle of
   any instruction (datasheet PDF 25).
2. The next IF1 runs but its result is ignored. The PC is not updated, and the
   instruction is fetched again after IRET.
3. The acknowledge cycle runs: 10 clocks plus any extra waits. The CPU reads the
   identifier, then switches to system mode.
4. Status saving pushes the PC, then the FCW, then the identifier onto the system
   stack (datasheet PDF 25).
5. The new FCW and PC are read from the program status area. For the Z8002 NVI
   block, Fig. 7-2 (refman PDF 230) puts the FCW at PSAP+0x18 and the PC at PSAP+0x1A.

   The review brief said 0x14/0x16. In Fig. 7-2, those are the non-maskable
   interrupt offsets.
6. IF1 of the handler starts.

The manual gives no clock count for steps 4-5. A parameterised estimate:

    T_nvi = T_IF1abort + T_ack + T_save_load
          = 3 + (10 + w_ack) + 30  ≈ 43 clocks (w_ack = extra ack waits = 0)

- T_save_load is taken from SC: SC = 33 (p280), minus its 3-clock opcode fetch. SC
  saves the same kind of state and loads a new PS from the PSA.
- Wait states on the five memory cycles would add to the total.
- **DERIVED/UNVERIFIED.** This number is a default for the model. It has to be
  measured on real silicon.
- MAME charges 0 cycles for interrupt entry (`Interrupt()` in z8000.cpp).

## Assumptions

- Refresh is assumed disabled. Reset disables it (datasheet PDF 29), and the counts
  in the table include no refresh cycles.
- No memory wait states.
- Where the manual prints a single value for JR (6) and DJNZ (11), taken and not
  taken are assumed equal.

## Validation

    python3 -I check_csv.py /nobackup/tasks/polepos/artifacts/z8002-usage/forms.tsv
    python3 -I check_csv.py --self-test /nobackup/tasks/polepos/artifacts/z8002-usage/forms.tsv

The first command checks:

- the header, field values and sort order
- that every forms.tsv form is covered, and that every non-special row belongs to a
  form in forms.tsv
- that each form has exactly one base timing
- that `mame_cycles` agrees with forms.tsv
- that the set of differences from MAME equals the pinned list in the script

The special rows are excluded from the MAME comparison. MAME's run-time
`mult_zero` correction (−52, z8000ops.hxx) is applied before comparing.

`--self-test` runs these mutations, each of which must be rejected:

- the base DIV row removed
- the JP cc,@Rd not_taken row removed
- JR with both `-` and `taken`
- LD Rd,Rs set to 30
- a form that is not in forms.tsv

## Disagreements with MAME z8000tbl.hxx

| form                               | Zilog (NS)               | MAME         | evidence                         |
|------------------------------------|--------------------------|--------------|----------------------------------|
| `ldb addr(Rd),Rbs` (X store, byte) | 12                       | 11           | p277, p119                       |
| `ldl address,RRs` (DA store)       | 14                       | 15           | p277, p119 (MAME swaps DA and X) |
| `ldl addr(Rd),RRs` (X store)       | 15                       | 14           | p277, p119                       |
| LDM IR, load and store             | 11+3n                    | 11           | p278, p139, p140                 |
| LDM DA, load and store             | 14+3n                    | 14           | p278, p139, p140                 |
| SLL/SLLL/SRA/SRAL/SRL/SRLB/SRLL #n | 13+3·max(n,1)            | 13           | p280, p281, p194, p196, p198     |
| JP cc,@Rd not taken                | 7                        | 10           | p276, p115                       |
| RET cc not taken                   | 7                        | 10           | p279, p172                       |
| DIV divisor zero                   | 13 (derived)             | 107          | p100 note 2                      |
| DIV overflow, case 3               | 25 (derived)             | 107          | p100 note 2                      |
| NVI acknowledge / entry            | 10 (ack) / ≈43 (derived) | 0            | datasheet PDF 25                 |
| RESET to first IF1                 | 9                        | not modelled | datasheet PDF 29-30              |

MAME agrees with Zilog on:

- MULT word with a zero multiplier: 18, 19 or 20
- JP cc,DA: 7
- JR: 6
- DJNZ: 11

## Open points

- The total NVI entry time is derived (≈43). It must be measured on silicon.
- DIV case 4 is assumed to take 107. The 13 and 25 values are derived from note 2.
- Appendix C gives DIVL DA as 745, but the instruction page (p99) prints 445,
  which looks like a typo. Pole Position does not use DIVL.

## Timing bench

`test.v` in this folder measures the RTL against this table. It is a simunit
folder (`init.go` runs `jtz8000test prepare timing`, which also generates the
microcode), and `../z8002/sim.sh --timing` runs it by hand.

- `cases.yaml` holds one program per row: setup lines, the measured
  instruction, the expected next instruction for branches, and the data
  transactions used by the bus bench (`../z8002/bus`). `jtz8000test timing`
  fails when a row has no case or a case matches no row.
- Expected value: `cycles_fixed + cycles_per_iter × f(n)` with f = n (LDM) or
  max(n,1) (static shifts), for every `n` listed in the case; conditional rows
  (`taken`, `not_taken`) and the DIV/MULT special rows (`div_zero`,
  `overflow_case3`, `overflow_case4`, `mult_zero`) get their own programs.
- Measured value: cen steps between the `sim_ni` pulse of the measured
  instruction and the next one, divided by 4, with WAIT low and an ideal
  memory. The bench also checks that the next instruction is the expected one,
  so a branch case cannot measure the wrong path.
- RESET: cen steps with `rst` low up to the `ni` step of the first
  instruction, expected (9 + 3) × 4 = 48 (the reset cost includes the first
  IF1).
- NVI_ACK is checked by the bus bench (status 0110 transaction).
- `jtz8000test timing` also checks that each case's measured instruction
  matches the opcode of its form (`testgen/handlers.tsv`).
- An entry is done when its form is covered by a done test in
  `../z8002/tests.yaml`. A todo entry that halts is reported as `todo`; one
  that matches as `XOK`.
- Negative control in every run: one passing entry is re-measured with one
  T-state of WAIT on every transaction; the bench must see exactly 4 more
  steps per transaction and report a mismatch. A todo entry that matches
  (XOK) fails the run unless `ALLOW_XOK` is defined. `../z8002/stub/negative.sh` also checks
  that an off-by-one T-state in the stub fails the bench. The Go tests in
  `../../testgen` check the oracle parser and the expected-value formula on
  synthetic tables (missing case, extra case, changed row).
