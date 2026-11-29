# jtz8000 bus-sequence bench

Checks the bus transactions of every instruction form, with WAIT off and with
WAIT asserted for k=1 and k=2 extra T-states. It runs the programs of
`../../timing/cases.yaml` (the same image as the timing bench) and the
expected sequences that `jtz8000test timing` writes to `gen/bus.exp`.

Run with `../sim.sh --bus`, or `simunit.sh --run modules/jtz8000/ver/z8002/bus`.

## Which transactions belong to an instruction

The Z8000 fetches the first word of the next instruction (IF1) while the
current one finishes (instruction look-ahead). In the microcode, the
instruction that ends with `ni` has already issued that fetch. The bench
therefore takes the transactions that start between the measured
instruction's `sim_ni` pulse and the next one (`sim_ni` or `sim_int`). For an
instruction of w words with d data accesses that window holds, in order:

1. the instruction words 2..w (status 1100, program space), at PC+2, PC+4...
2. the data accesses, as listed in the case's `bus:` field;
3. IF1 of the next instruction (status 1101), at the fall-through address or
   at the branch target given by `next:`.

So the count is (w-1) + d + 1 = w + d. The words come from the assembler
listing, so they need no hand-written expectation.

## Data accesses

Each form's accesses follow from its definition in the reference manual
(chapter 6.7) and its addressing mode:

| kind                                                                       | accesses                                                                |
|----------------------------------------------------------------------------|-------------------------------------------------------------------------|
| load from IR/DA/X/BX                                                       | one read (byte or word); long: two word reads, address then address+2   |
| store to IR/DA/X                                                           | one write; long: two word writes, high word first                       |
| read-modify-write (INC, DEC, RES, SET, EX @R)                              | read then write of the same address                                     |
| CLR memory                                                                 | one write of 0, no read                                                 |
| CP/TEST/BIT memory                                                         | one read                                                                |
| LDM n                                                                      | n word reads or writes at consecutive addresses                         |
| PUSH/CALL/CALR                                                             | one stack write (status 1001) at SP-2; PUSHL two writes, SP-4 then SP-2 |
| POP/RET taken                                                              | one stack read; POPL two; IRET three (identifier, FCW, PC)              |
| R, IM, LDA, LDAR, shifts, MULT/DIV with R or IM, JP/JR/DJNZ, RET not taken | none                                                                    |

Accesses through R15 use the stack status (1001), as in MAME
(`reg == SP ? m_stack : m_data`); everything else uses data (1000).

Assumptions behind the expected sequences (the reference manual gives cycle
counts, not the transaction order; silicon may contradict them):

- all instruction words are fetched before any data access;
- the stack status 1001 is used only for references through R15;
- byte writes put the byte on both halves of the bus;
- long transfers move the high word first; PUSHL writes the high word at
  SP-4, then the low word at SP-2;
- no dummy reads. If silicon shows them, they can only be in RET taken,
  JP @R taken and LDM, where the cycle counts leave room.

## Checks per transaction (WAIT off)

- status ST3-ST0, read/write, byte/word, address and (for writes) the data,
  sampled while DS is active; status, address, B/W and N/S must not change
  from the AS step to the end of DS; N/S=1 (all programs run in system mode).
  Byte writes must carry the byte on both halves of `dout`.
- `bcap` is high for exactly one step per memory transaction, at step 9, and
  never during the NVI acknowledge.
- `din` is valid only during the capture step (`TIGHT_DIN`), so a capture at
  the wrong step reads X.
- the transaction starts a whole number of T-states after `sim_ni`.
- edge steps, counted from the step where AS goes active, pinned to the
  contract (plan.md, Phase 2 review; Zilog Fig. 9-3; T1 = steps 0-3, T2 = 4-7,
  T3 = 8-11). "Off" is the first inactive step. Macros `BUS_*` in `test.v`:

| edge                       | step                                                                            |
|----------------------------|---------------------------------------------------------------------------------|
| AS inactive                | 2 (AS covers 0-1)                                                               |
| read DS active / inactive  | 4 / 10 (covers 4-9, capture at 9)                                               |
| write DS active / inactive | 6 / 10 (covers 6-9)                                                             |
| acknowledge DS             | about 20 / 30, checked within 2 steps                                           |
| rd or wr                   | active by the time DS goes active, until DS ends (or into the next transaction) |
| bus idle                   | by step 12 (acknowledge 32)                                                     |

- every transaction of the same kind (read, write, acknowledge) has the same
  AS/DS/rd-wr edges. The first one seen is printed as `edges read: ...`.

## Checks with WAIT

WAIT is held high from step 4 of every transaction for 4k steps, which gives
exactly k samples whatever step of T2 samples it. Expected:

- the same transactions, in the same order, with the same address, status
  and data;
- transaction j starts 4k·j steps later;
- edges before step 4 do not move, edges at step 8 or later (and the end of
  the transaction) move by exactly 4k, edges in T2 either stay or move by 4k;
- the instruction takes exactly 4k steps more per transaction.

Two more runs pin the sampling step: WAIT high only at step 5 must add exactly
4 steps per transaction, and WAIT high only at steps 4, 6 and 7 must add
nothing and move no transaction.

## NVI acknowledge and RESET

`NVI_ACK` enables NVI and raises it with a write to FFF0h. The window runs from
the measured instruction's `sim_ni` to the handler's, and must hold exactly:
the address word and the write of the measured instruction, the aborted IF1,
one acknowledge (status 0110, at least 40 steps until the next transaction,
`rd`, `wr` and `bcap` low, DS about 20-29),
three stack writes at SP-2 (PC of the aborted IF1), SP-4 (FCW 4800h) and SP-6
(the bench's identifier A5C3h), the reads of PSAP+18h and PSAP+1Ah (any memory
status) and IF1 of the handler. The entry length is printed as info.

`RESET` runs from the release of `rst` to the first `sim_ni`: reads at 0002h
and 0004h (any memory status), then IF1 at the reset PC.

## Self-test

`../stub/negative.sh` injects defects in the stub (wrong write DS step,
WAIT ignored, extra transaction, wrong store address, late capture strobe,
WAIT sampled at step 6) and checks that this
bench rejects them.
