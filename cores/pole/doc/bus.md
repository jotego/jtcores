# Pole Position shared bus: model A

`hdl/jtpole_bus.v` holds every bus policy of the core: who owns the shared
system bus in each T-state, the WAIT answers to the three CPUs, the CPU port
of the three video RAMs and the VHP/RVP/CHACL registers. The video circuits read
the RAMs through the second BRAM port, so the picture never depends on the
model. This file lists what the model takes from the schematics and what it
assumes. Plan: `/nobackup/tasks/polepos/plans/core-plan.md`, section 2.6.

We own no board, so nothing here is measured. The 08XX and 10XX customs and
the PAL-1/PAL-3 equations are not documented.

## What the sheets show

Schematic SP-218 8th printing, sheet = PDF page - 4 for sheets 5A to 8A.

- Sheet 5A/5B: each Z8002 (3A = Microprocessor A = MAME `sub2`, 4N =
  Microprocessor B = MAME `sub1`) drives the system bus DB15-0 through two
  customs 10 (4F/3F on 5A), one per byte, enabled by DBENH/DBENL from PAL-1
  (5C). PAL-1 inputs: ST3-ST1, B/W (Z8002 pin 27, labelled RESERVED on the
  sheet), DS, BAD15-13, BAD0, 2H. PAL-1 pin 16 drives the CPU /WAIT (pin 23).
  The customs 10 get 2H and 6M and drive the open-collector EXWAIT (pull-ups
  4PL).
- The Z8002 clock is CCK = /1H (7N inverter, sheet 6A), the same clock as the
  Z80. One T-state is one 1H period: two pixels, four 12 MHz steps, and it
  starts when 1H falls, i.e. when hdump becomes even.
- Slot polarity, from the review of 2026-11-28: sheet 8A, both halves of the
  LS109 6L have /CLR = /2H, and the lower half enables the LS367 8F section
  that drives CKL low, so the Z80 write strobe CKL can only be active while
  2H = 0. Sheet 11A: with 2H = 1, LS368 6B forces AB14-AB13 low and drives
  "2B-2H" high. Sheet 12A: in PROMs 6D/6E (CRC 4330a51b) the rows with
  A4 = 2B-2H = 1 enable several RAMs at once (video scan), the rows with
  A4 = 0 one select per CPU region. So the video owns the bus while 2H = 1
  and the CPUs while 2H = 0. Track A defines hdump[1] as the board 2H
  (`jtpole_video.v`: H counter 0-383 of custom 07, hdump[0] = 1H).
- Sheet 8A: the Z80 reaches the low byte of the same bus through LS367
  buffers and the custom 08 at 6H. Its WREQSYS output is the Z80 /WAIT.
- NVI (sheet 5A, LS74 5A, both halves): the first flip-flop clocks AD0 on
  NMIACK (PAL-1 output 17, a write to 6000-7FFF); its Q holds the second
  flip-flop clear. The second one has D and /PR pulled up, is clocked by
  VBLANK and its /Q drives /NVI. RESA does not reach either flip-flop. Sheet
  5B repeats it for Microprocessor B. So the enables are private (MAME shares
  one variable, `pp.cpp:314-321`).

## Model A

```
T-state (CCK) | t-1 |  t  | t+1 | t+2 | t+3 |
2H            |  0  |  1  |  0  |  1  |  0  |   CPU half: 2H = 0 (CPU_2H)
CPU X access  | T1  | T2  | T3  |               T3 falls in a CPU half: no wait
CPU Y access        | T1  | T2  | TW  | T3  |   WAIT=1 in T2: one wait state
```

1. The bus alternates one video T-state (2H = 1) and one CPU T-state
   (2H = 0). The video slots are invisible here because the video uses its
   own BRAM port.
2. A Z8002 transaction with A15=1 is a shared-bus transaction (PAL-1 sees
   BAD15). It must have its T3 in a CPU half that it owns. A lone CPU waits 0
   or 1 T-state depending on its phase. Transactions below 8000 (ROM, IC25,
   the 6000 latch) and the NVI acknowledge never wait.
3. Handshake: WAIT is high from the start of a shared transaction until the
   bus grants it a slot (and stays low until the next AS). At the end of
   T-state t the bus grants slot t+2 if it is a CPU half and latches the
   address, data, byte lanes and R/W; the read is done in t+1 (a video half,
   so no other write can come in between) and the write in t+2. A CPU whose
   phase moved after a latency stall still gets correct data: only its
   number of wait states changes (`latency.sh`).
4. Priority, fixed: sub2 (Microprocessor A) > sub1 (Microprocessor B) > Z80.
   A Z8002 that loses its slot waits two more T-states (EXWAIT).
5. The Z80 asks for the bus while it addresses 4000-5FFF with RD or WR low.
   At the end of a T-state it gets the next one if that is a CPU half that no
   Z8002 owns. Address, data and direction are latched at the grant, the
   read data reach `z_din` two clocks into the slot and WREQSYS is released
   then, so the access does not depend on the Z80 clock phase (the ROM-wait
   recovery of `jtframe_z80wait` can give the T80 early enables). An
   uncontended Z80 access waits until the next CPU half.
   Bench `boot` (Z80 polling while a Z8002 runs): 1,582,517 accesses served
   in the T-state after the request, 228,558 two T-states later and 20,142
   four (lost to a Z8002). Only D7-0 are written; reads return D7-0.
6. Unmapped shared reads (B000-BFFF, C000-FFFF, Z80 5800-5FFF) return 0, as
   in MAME. C000/C100 (A15-14=11, A10-9=00, mirror 38FE) write VHP/RVP with
   byte lanes (even address = D15-8), through the `vmmr` block of `cfg/mmr.yaml`.
   CHACL is written when the Z80 writes LS259 bit 7, and cleared when the Z80
   board resets (power-up or watchdog), like the LS259.

Assumptions not confirmed by the sheets:

- whether T3 (model A) or T2 must fall in the CPU half: the customs 10 may
  latch the data, which would move the slot by one T-state;
- the priority order and the cost of a lost slot;
- the Z80 timing inside custom 08: the model releases WREQSYS early in the
  slot, the smallest wait the 2H gating of CKL (sheet 8A) allows;
- the Z80 sound RAM (custom 08 at 8H, WSG scan) has no wait states: the core
  uses a dual-port BRAM.

## RTL notes (`jtpole_bus`)

Sheets 5A, 5B, 8A, 12A: customs 10XX and 08XX, PAL-1, bus slots and
WAIT/EXWAIT, the CPU port of the three video RAMs and the VHP/RVP/CHACL
registers. Video RAMs and registers as seen by the CPUs (word addresses, 16
bits):

| CPU   | oram      | rvram     | vvram     | registers                              |
|-------|-----------|-----------|-----------|----------------------------------------|
| Z8002 | 8000-8FFF | 9000-9FFF | A000-AFFF | C000 VHP (10 bits), C100 RVP (12 bits) |
| Z80   | 4000-47FF | 4800-4FFF | 5000-57FF | A007 bit 0 CHACL (Z80 sees D7-0 only)  |

- Grants: at `tend` of T-state t, a Z8002 already in its transaction gets
  slot t+2 if it is a CPU half (T1 in t means T3 in t+2: no wait). `nxt`
  marks the owner of the slot after the next T-state, `acc` the owner of the
  next one. The Z80 gets t+1 if it is a CPU half and no Z8002 owns it.
- Read data are taken two clocks after the grant (BRAM latency) and held
  until the next access. The Z80 address, data and direction are latched at
  the grant too, and WREQSYS goes high once the read data are in `z_din`, so
  the access does not depend on the Z80 clock phase (ROM-wait recovery
  enables).
- Simulation checks (always on, they print ERROR): every Z8002 bus cycle
  starts on step 0 of a T-state, and every access T-state is a CPU half.
  Statistics: wait states per shared access (T-states from AS to the slot,
  minus T1 and T2) and T-states from the Z80 request to its slot (0: the
  next T-state).
- `POLE_RAILS` (simulation only, for gameplay runs): the MAME cheats "Always
  drive at Maximum Speed" and "Invincibility". From frame `POLE_RAILS` on,
  CPU reads of Z80 40B8 (oram word 0B8, D7-0) give FF and of 4630 give 01.
  With the gas pedal released the car then follows the road on its own and
  qualifies. A stray `-d POLE_RAILS` cannot put the cheat in an RBF.

## CPU phase

`jtpole_tstate` gives the step of each `pxl2_cen` inside the T-state. Both
`jtpole_sub` and `jtpole_bus` instantiate it. `jtpole_sub` releases each
Z8002 reset at a T-state start so that its bus cycles begin on step 0;
`jtpole_bus` prints `ERROR: subN bus cycle out of phase` if an AS pulse ever
starts elsewhere, and an ERROR if an access falls outside the CPU half. A
latency stall of `jtz8000_cenwrap` moves the CPU against the bus phase until
the lost steps are replayed; the handshake keeps the data right, and
`jtpole_sub` reports it: sticky `stl` bits in `st_dout` (debug_bus[1:0]=1,
bits 7-6), `halt` bits for an unimplemented instruction (debug_bus[1:0]=0,
bits 7-6) and the stall count in simulation. Pause (`dip_pause`) stops whole
T-states and the watchdog.

## Bench: `ver/bus`

`ver/bus/sim.sh [-l romlat] [-k] [-t] [-s] [tests]` builds `jtpole_sub` +
`jtpole_bus` with Verilator, the ROMs (fixed latency, default 16 clk), the
three RAMs and a behavioural Z80 at 1H. The firmware is in `ver/bus/fw` (ASL,
`cpu z8002`); F400-F40F is a mailbox the bench snoops. A test fails without a
PASS line or with any ERROR, halted, overflow, out-of-phase or STALL line
(`-s` allows the last ones, for latency sweeps). The bench also checks that
no RAM is written while the board 2H is 1. `latency.sh` runs share and ram1
for ROM latencies of 16 to 96 clk. Tests:

| test              | what                                                                                                                                                                                                   |
|-------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| ram1, ram2        | (a) RAM test of 8000-AFFF by one CPU without using RAM: words, complement, byte lanes read back as words and bytes                                                                                     |
| share             | (b) both CPUs and the Z80 at full speed: disjoint regions checked by each CPU, then the same words; a shadow memory in bus order checks every shared read of the three CPUs and the final RAM contents |
| wait1             | (c) loops of known length: shared reads/writes against the same loop on ROM, one CPU, checked against the model prediction                                                                             |
| wait2             | collision: both CPUs run wait1 from the same reset; the first shared access of both wants the same slot, sub2 must win (0 waits) and sub1 lose it (+2 T-states); then the one-CPU figures for both     |
| nvi               | (d) one NVI per frame for 8 frames; then sub1 runs a handler of 1.5 frames (must lose exactly one VBLANK each time) and sub2 a short one (loses none)                                                  |
| nvipriv           | sub1 enables its NVI latch, sub2 sets NVIE but keeps its own latch at 0: sub2 must never be interrupted                                                                                                |
| ic25              | PP2 IC25 on sub1 4000-5FFF: 192 (signed, unsigned) pairs read back as low/high bytes and checked against MULT                                                                                          |
| boot:<set>, boots | real sub ROMs of each set in `$ROM` with the Z80 side of the boot handshake driven by the bench (Z80 0e79-0eb8): ROM checksum and RAM test result, jump to 0006 (PP2 sub2: 0008), NVI every frame      |

Results (2026-11-28, ROM latency 16 clk, zero wrapper stalls in every test):

- ram1/ram2: 55296 shared accesses, 30719 with 0 waits and 24577 with 1.
- share: 20480 shared reads checked against the shadow memory, 0 errors;
  79944 Z80 accesses interleaved (the bench Z80 ends each cycle one clock
  after WAIT goes high); final RAM equal to the shadow.
- wait1 (one CPU, wait states per access, prediction in brackets): read loop
  of 18 clocks 0 (0), 21 clocks 254/256 (1), write loop of 19 clocks 1 (1),
  22 clocks 0 (0), two reads 9 clocks apart in a 25-clock loop 256/512 (one
  of the two). The odd-loop read gives 254 rather than 256 because the
  first iteration starts in phase.
- wait2: sub1's first marker is 2 T-states after sub2's; then both show the
  one-CPU figures.
- nvi: NVI frames sub1 2-10 then 12, 14, 16 (one VBLANK lost per long
  handler), sub2 2-17 (none lost). nvipriv: sub1 12 NVIs, sub2 0.
- boots: all 11 sets pass (both CPUs report 00, reach 0006/0008 and take one
  NVI per frame); polepos2b needed NOP in jtz8000. The ROM/RAM test takes
  78 frames per CPU (polepos2b sub1: 73).
- latency.sh: share and ram1 pass from 16 to 96 clk; stalls start at 40 clk.
- Mutations that must fail (2026-11-28 review): CPU_2H = 1, sub1 > sub2,
  no exclusion between the Z8002, one NVI enable for both CPUs, IC25
  unsigned x unsigned, and the Z80 handshake without latches: each one is
  caught (`/nobackup/tasks/polepos/artifacts/trackC/mutate.sh`,
  `mutations.txt`).
- boot (polepos) with `-t`: the PC traces equal a MAME trace (polepos, MAME
  e5a5a102889) for 584421 (sub1) and 584426 (sub2) instructions, up to the
  first poll of 8090/8094, which depends on the Z80 (the bench Z80 answers
  sooner than the real program).

## Whole-core boot (jtsim, C2)

`jtpole_main` runs the Z80 at one T-state per CCK (`pxl_cen & hdump[0]`),
SDRAM ROM latency through `jtframe_z80wait` (with recovery) and the shared bus
through the real WAIT pin. Reference: MAME e5a5a102889 traces of polepos
(`ver/cmptrace.py core.trace mame.tr [--z80rom main.bin --resync 3]`, core
traces from `jtsim -d POLE_TRACE`, full ROM download, 8 s). Results after
the review fixes (2026-11-28, track B customs):

- Z80: 1,152,978 instructions equal to MAME. The first difference is the
  poll of 4048 (Z80 0EA4) while sub1 runs its ROM/RAM test: the core's sub1
  takes longer than MAME's (Zilog cycle counts plus model A wait states), so
  the Z80 polls once more. This is the first timing-dependent branch.
- sub1: equal up to the 8090 poll (584,431 instructions); sub2: equal for
  the whole 5 s MAME trace (1,033,780). Both reach 0006 at frame 341 (MAME
  writes 404A=1 around frame 350) and then take one NVI per frame.
- Latency wrapper stalls: 0 with the jtsim SDRAM model.
- Shared RAM at 7 s and 8 s against MAME: alpha tile codes identical (the
  colour of the title logo cycles, so its attribute byte depends on the
  frame phase); road RAM identical; object and view words differ where the
  attract animation is at another phase.
- NVI budget in play (`ver/polepos/play.cab`: coin, start with the
  accelerator, qualifying lap with steering both ways; 2040 frames, about
  1000 of them racing): longest handler sub1 14,481 and sub2 34,546 CPU
  clocks (sub2's maximum was reached in the attract demo and not exceeded
  while racing) against 50,688 per frame: margins 71% and 32%. No NVI was
  lost after the boot. The race after qualifying (rival cars) was not
  reached.
- READY bit 1 now follows the sheet (128V = vdump[7], not inverted), the
  opposite of MAME; the boot path above does not read it.

jtsim with preloaded SDRAM banks uses a short download that ends after the
Z80 has started (frame 1 vs frame 0); the Z80 then diverges from MAME in that
frame (cause not investigated further, likely the download). Use a
full download (no `sdram_bank*.bin` preloaded) for trace comparisons.
`nvram.bin` must be a symbolic link (MAME starts from all ones), because the
scene helper deletes regular files. The trace files are flushed on every
line: the harness forks, and a child process would otherwise write a copy of
the buffered data into them.
