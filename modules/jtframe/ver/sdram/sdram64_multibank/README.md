# jtframe_sdram64 multi-bank read/write under refresh pressure

This simunit test drives all four banks of jtframe_sdram64 (HF=1, 100 MHz)
at the same time against the mt48lc16m16a2 SDRAM model and checks every
word read back.

## Set up

- Bank lengths: 64, 32, 64 and 64 bits. Bank 0 also writes (10% of its
  requests) and later reads check the written words.
- Bank 0 stays in one SDRAM row, so its requests are row hits and go straight
  from IDLE to READ. Banks 1-3 spread over 16 rows, so they often go through
  ACTIVE and wait in PRE_RD.
- Bank 0 is idle 10% of the time, the other banks 30%.
- The refresh tick comes every 512 clocks, three times as often as the JTFRAME
  default, so the refresh debt builds up and the refresh module raises help
  many times in a short run.

## What it checks

- Every burst read on every bank returns the words of its own address.
- No bank stalls for more than 8000 clocks.
- No bank sends a command while it is IDLE and help is set (the state cannot
  move then, so the command would not be tracked).
- The SDRAM model stops the run on any timing violation, such as tRAS when
  the refresh precharges all banks.
- help was active at least once, so the run reached the refresh-debt case.

## Files

- init.go writes four deterministic 32 kB files, sdram_bank0.bin to
  sdram_bank3.bin, loaded by both the SDRAM model and the bench.
- clean_up.sh removes them after the run.

Define SIM_TIME (ns) for a longer run. The +SEED_SKIP=n plusarg moves the
random sequence on by n values to try other request patterns.
