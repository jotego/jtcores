`timescale 1ns/1ps

// jtz8000 wrapper bench: the functional suite through jtz8000 (JTZ_WRAP:
// core, microcode ROM and jtz8000_cenwrap) or jtz8000_dual (JTZ_DUAL: two
// cores sharing the ROM), with a memory that answers 0 to OKLAT clocks late.
// The test body is ver/z8002/inc/functest.vh; see README.md.

module test;

`include "functest.vh"
