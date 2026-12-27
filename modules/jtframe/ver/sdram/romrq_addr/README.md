# ROM requester SDRAM address

Checks the SDRAM word address that `jtframe_romrq_bcache`,
`jtframe_romrq_lcache` and `jtframe_romrq_xscache` request on a miss. Each
cache has an 8-bit instance whose byte address is one bit wider than the SDRAM
word address, which is the case of a byte bus spanning a whole bank. The block
cache is also checked for narrower byte buses and for 16 and 32-bit buses.
