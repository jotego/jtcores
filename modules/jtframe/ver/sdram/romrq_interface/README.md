# ROM requester consumer interface

Runs `jtframe_romrq_bcache` and `jtframe_romrq_lcache` through independent,
identical `jtframe_sdram64` controllers and Micron SDRAM models, each at slot
offset 0 and at offset 4 words. For each consumer request it verifies that
`data_ok` only acknowledges known data, that the data matches the SDRAM
contents (word *w* holds `{w[7:0],~w[7:0]}`), that cache hits issue no SDRAM
request, and logs the latency from `addr_ok` to each response. Cache pin
waveforms are not compared directly because their internal hit handling differs.

The bank is 64-bit (`DOUBLE=1`): one burst fills both 32-bit entries of the
8-bit `bcache`. Requests to the second half of the 4-word block must hit, also
when the burst started in the upper half and wrapped to the lower one. Slot
offsets must be multiples of 4 words for that; `bcache` stops a simulation
otherwise.

The SDRAM model clock is 3 ns late and the controller uses `SHIFTED=1`, so data
comes from the right cycle.
