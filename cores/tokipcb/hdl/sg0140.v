// One SG0140 package. Toki straps {pin 37, pin 36} independently on four
// packages: U101=00 ABSEL, U1412=01 SORT48, U1411=10 VCHECK, U173=11 OHMAX.
// MODE is fixed at elaboration: only the selected behavior is instantiated,
// with no run-time mux or extra clock stage.
//
// This is a functional interface, not a physical pinout. The same package
// pins carry different signals in different modes. Only the selected mode's
// port group and its shared inputs are meaningful; other outputs are idle.
module sg0140 #(
    parameter [1:0] MODE = 2'b00
) (
    input        clk,
    input        rst,
    input        RDCLK,  // SORT48 and VCHECK
    input        H2,     // SORT48 and VCHECK

    // 00: ABSEL (sheet 10)
    input        cen,
    input  [3:0] PIC_A,
    input  [3:0] COL_A,
    input        COL_A_EN,
    input        MASK_A,
    input  [3:0] PIC_B,
    input  [3:0] COL_B,
    input        COL_B_EN,
    input        MASK_B,
    output [7:0] Q,
    output       ON_A,
    output       ON_B,

    // 01: SORT48 (sheet 14)
    input        VFIND_IN,
    input        XSDTS,
    input        ILD2,
    input        V1B,
    input        NH2,
    input        H2_2,
    input  [8:4] H,
    output       OVER48_OUT,
    output [5:0] DMA2_EA,
    output [5:0] DMA2_OA,

    // 10: VCHECK (sheet 14)
    input  [7:0] VPD,
    input        ODMARQ,
    input        OBUSAK,
    input        SDTS,
    input        VORIGIN,
    input        OVER256,
    input        OVER48_IN,
    input        VREVD_2,
    input        OBJEN_3,
    input        VCLK,
    input        VREV,
    input        NV256,
    output [3:0] VMT,
    output       EVNWR2,
    output       ODDWR2,
    output       OIBDIR,
    output       OBUSRQ,
    output       VFIND_OUT,

    // 11: OHMAX (sheet 17)
    input        NOOBJ,
    input  [8:4] OVD,
    input        HREV,
    input        CTLT1,
    input        CTLT2,
    output [8:4] OH,
    output [4:0] ADDR,
    output       NOOBJ_CT2
);

generate
    if (MODE == 2'b00) begin : gen_absel
        sg0140_absel u_mode (
            .clk(clk), .cen(cen),
            .PIC_A(PIC_A), .COL_A(COL_A), .COL_A_EN(COL_A_EN), .MASK_A(MASK_A),
            .PIC_B(PIC_B), .COL_B(COL_B), .COL_B_EN(COL_B_EN), .MASK_B(MASK_B),
            .MODE(2'b00), .Q(Q), .ON_A(ON_A), .ON_B(ON_B)
        );
    end else begin : gen_no_absel
        assign Q    = 8'hff;
        assign ON_A = 1'b0;
        assign ON_B = 1'b0;
    end

    if (MODE == 2'b01) begin : gen_sort48
        sg0140_sort48 u_mode (
            .clk(clk), .rst(rst), .RDCLK(RDCLK), .VFIND(VFIND_IN),
            .XSDTS(XSDTS), .ILD2(ILD2), .V1B(V1B), .NH2(NH2),
            .H2(H2), .H2_2(H2_2), .H(H),
            .OVER48(OVER48_OUT), .DMA2_EA(DMA2_EA), .DMA2_OA(DMA2_OA)
        );
    end else begin : gen_no_sort48
        assign OVER48_OUT = 1'b0;
        assign DMA2_EA    = 6'd0;
        assign DMA2_OA    = 6'd0;
    end

    if (MODE == 2'b10) begin : gen_vcheck
        sg0140_vcheck u_mode (
            .clk(clk), .rst(rst), .VPD(VPD), .ODMARQ(ODMARQ), .OBUSAK(OBUSAK),
            .SDTS(SDTS), .VORIGIN(VORIGIN), .OVER256(OVER256), .OVER48(OVER48_IN),
            .VREVD_2(VREVD_2), .OBJEN_3(OBJEN_3), .H2(H2), .RDCLK(RDCLK),
            .VCLK(VCLK), .VREV(VREV), .NV256(NV256), .VMT(VMT),
            .EVNWR2(EVNWR2), .ODDWR2(ODDWR2), .OIBDIR(OIBDIR),
            .OBUSRQ(OBUSRQ), .VFIND(VFIND_OUT)
        );
    end else begin : gen_no_vcheck
        assign VMT       = 4'd0;
        assign EVNWR2    = 1'b1;
        assign ODDWR2    = 1'b1;
        assign OIBDIR    = 1'b1;
        assign OBUSRQ    = 1'b1;
        assign VFIND_OUT = 1'b1;
    end

    if (MODE == 2'b11) begin : gen_ohmax
        sg0140_ohmax u_mode (
            .clk(clk), .rst(rst), .NOOBJ(NOOBJ), .OVD(OVD), .HREV(HREV),
            .CTLT1(CTLT1), .CTLT2(CTLT2), .OH(OH), .ADDR(ADDR),
            .NOOBJ_CT2(NOOBJ_CT2)
        );
    end else begin : gen_no_ohmax
        assign OH        = 5'd0;
        assign ADDR      = 5'd0;
        assign NOOBJ_CT2 = 1'b0;
    end
endgenerate

endmodule
