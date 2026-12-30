// Toki-PLD20V.M22.jed (schematic sheet 1).
module PLD20 (
    input  AS_n,
    input  UDS_n,
    input  LDS_n,
    input  RW,
    input  BG_n,
    input  MBUSDIR,
    input  OBUSDIR,
    input  FC0,
    input  FC1,
    input  FC2,

    output BUSOPN,   // High while memory or object DMA owns the bus
    output MWRLB,    // Active low
    output MWRMB,    // Active low
    output MRDLB,    // Active low
    output MRDMB,    // Active low
    output BUSAK,    // Active low
    output BGACK_n,  // GAL output is active-high; 68000 /BGACK asserts low
    output VPA_n     // Active low
);

    // The JED's /o12 equation is inverted to obtain the BUSOPN pin level.
    assign BUSOPN  = ~(MBUSDIR & OBUSDIR);                          // from o12_n
    assign MWRLB   = ~((~AS_n) & (~LDS_n) & (~RW));                 // from o13_n
    assign MWRMB   = ~((~AS_n) & (~UDS_n) & (~RW));                 // from o14_n
    assign MRDLB   = ~((~AS_n) & (~LDS_n) &  RW);                   // from o15_n
    assign MRDMB   = ~((~AS_n) & (~UDS_n) &  RW);                   // from o16_n
    // JED o17_n: acknowledge once the CPU has ended its current bus cycle
    // and asserted its active-low bus grant.
    assign BUSAK   = ~(AS_n & (~BG_n));                              // from o17_n
    assign BGACK_n =  (MBUSDIR & OBUSDIR);                          // from o18 (active high)
    assign VPA_n   = ~((~AS_n) & (~LDS_n) & RW & FC0 & FC1 & FC2);  // from o19_n

endmodule
