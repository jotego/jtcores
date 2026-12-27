# jtmb88 per-instruction tests

`init.go` assembles one short program per case (`rom.hex`, 1kB each) and
writes the expected state (`cases.txt`, -1 means not checked) and the case
names (`names.txt`). Each case starts from reset with cleared RAM and runs
until the CPU is about to execute the `HALT` address. The bench then checks the
registers, flags, ports, timer, serial buffer, up to two RAM nibbles and the
number of machine cycles since reset.

The bench also counts the O, P and R write strobes and reads SO, and it
checks that all 126 cases ran. `.simunit` runs it three times: default
parameters, `CEN_DIV=1` and `ROMW=11`/`RAMW=7`.

The expected values were worked out by hand from Table 5 of the MB8840 data
sheet. Cases that depend on behaviour the data sheet does not give follow
`modules/jtmb88/README.md` and are marked in `init.go`: interrupt vectors,
interrupt entry time, timer prescaler and serial phase, ST after instructions
marked "not affected", the JMP page (`jmp_page`), CF after DAA/DAS
(`daa_cf`, `das_cf`) and the borrow polarity of SBC, C, CI and CYI.

Stimulus per case: K and R inputs, SI level, up to two IRQ falling edges with
a pulse width in `cen` pulses (or held low), TC pulses (falling at cycles 10,
12, 14...) with a width in `cen` pulses, and SC pulses (falling at cycles 10,
16, 22..., rising three cycles later). Define `DUMP` for a waveform.

The serial port cases with the internal shift clock print the jtmb88 warning
about the SC output pin once per run. That is expected: the warning marks the
missing SC output, which these cases do not need.
