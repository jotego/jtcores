# MiSTer regression audio capture

Unit test for `jtframe_mister_audcap`, driven through the real
`jtframe_mister_uio` transport. The testbench sends AUD_CTRL (0x93) and reads
AUD_STATUS (0x95) as Main would. It drains the 256-record test ring from a DDR
model that has random `busy` stalls. A video writer model competes for the
same DDR client with random 32-beat bursts.

The reader checks the records independently of the module. Each record's
samples and CAB tag must match those the testbench sent at that strobe. The
sequence number must have no gaps, padding may come only after the last sample
and stay under one burst, and the record count must be whole bursts. Every
video word must arrive unchanged, and no write may be outside the ring or
without DDR ownership.

Cases: a recording across the CAB start with several ring wraps, plus the
measured sample period; malformed control commands; a restart without video
traffic; a DDR stall that overflows the FIFO, which must give one sequence
gap and the overrun flag; DDR becoming unusable, which must stop the recording
with a fault and refuse a new start; and a new CAB session resetting the tags.
