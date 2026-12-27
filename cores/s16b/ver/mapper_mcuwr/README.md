# jts16b_mapper: first MCU write

The CPU writes to work RAM while the MCU writes a mapper register for the
first time. The MCU write must reach its register, and the CPU data must not
be written to the mapper. The mapper stops taking CPU writes after the first
MCU write, so a selection based on the old CPU ownership used the CPU address
and data for that MCU write. In wb3 this overwrote a region register and
unmapped the I/O area.
