# Cache data coherence

Run `sby -f coherence.sby` in this directory or use the
[formal runner](../../../doc/formal.md). The check uses ABC bmc3 through
112 steps. Bitwuzla produces a witness for the complete sequence.

The RTL includes the controller, request logic, tag array, data array and
JTFRAME dual-port RAMs. One 16-byte block with a 16-bit CPU port serves two
competing lines. The initial 32 bytes, target word, probe offset, two data
words and both byte masks are arbitrary constants. The shadow memory
updates only on completed CPU stores. The backing memory changes only on
external writeback beats.

1. Store into a cold line and probe any word in it without another fill.
2. Read the other line, forcing dirty eviction. Check every outgoing word
   and compare the entire backing memory with the shadow.
3. Reload the original word, update it on a hit, then flush and compare again.
4. Invalidate and read the original word through a fresh fill.

The check requires four fills, two writebacks and completion by cycle 109.
The witness includes complementary byte masks and a change to memory.
The bus model acknowledges immediately, samples write word zero at ack
and returns read word zero three cycles later. Subsequent beats are contiguous.
This is a bounded transaction sequence. It does not cover arbitrary histories,
other geometries, concurrent masters, variable latency or physical SDRAM timing.
