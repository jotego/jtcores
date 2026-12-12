// Sheet-14 object snapshot DMA and per-line list discovery.
// Standard TTL parts and recovered PLD24 remain explicit; VCHECK/SORT48 are
// inferred custom-IC modes. Physical U141 is replaced by registered FPGA BRAM,
// so the common-clock edge/read phases are FPGA timing accommodations. The
// former timeout/epoch-valid recovery experiment is removed: ownership now
// follows the PCB contract until the complete 256-entry refresh terminates.
// FDA traverses 1,024 16-bit source words = 256 descriptors x four words.
// U149/U1418 select RAM word offsets 0x6c00..0x6fff; CPU-visible byte addresses
// are 0x06d800..0x06dfff (CPU word addresses 0x36c00..0x36fff).
module OBJDMA(
    input             clk,
    input             rst,
    input             STARTV,
    input             VCLK,
    input             RDCLK,
    input             RD_VPOS,
    input      [3:0]  ND1,
    input      [8:4]  ND2,
    input             HREVD_1,
    input             VREVD_1,
    input             SPR1_1,
    input             SPR2_1,
    input             OBJEN_1,
    input             DLHD,
    input             ODMARQ,
    input             OBUSAK,
    input             VORIGIN,
    // Retained wrapper name; literal sheet-14 SEI0050 H counter pins.
    input       [8:0] H_POS,
    input             VREV,
    input             NV256,
    input             H_128, // retained unused compatibility alias of H_POS[7]
    input             H_256, // retained unused compatibility alias of H_POS[8]
    input             V1B,
    //output
    output            MATCHV,
    output            XOBDIR,
    output            RAM2VLD,
    output     [10:1] FDA,
    //output            DMARD,
    output      [3:0] VMT,
    output            EVNWR2,
    output            ODDWR2,
    output            OIBDIR,
    output            OBUSRQ,
    output            OBUSDIR,
    output      [5:0] DMA2_EA,
    output      [5:0] DMA2_OA,
    output            ODH,
    output            SPR1_2,
    output            SPR2_2
);

wire [7:0]VPD;
wire VREVD_2;
wire SDTS, XSDTS;
reg  vclk_d;
wire vclk_rise = VCLK && !vclk_d;

always @(posedge clk) begin
   if (rst)
      vclk_d <= 1'b0;
   else
      vclk_d <= VCLK;
end

// start DMA one time per frame at VBLANK (STARTV)
// scan whole CPU sprite ram from 0 to 1023
// Clarification: those are 1024 16-bit words, four words for each of 256
// descriptors. HVPOS decodes them and U141 stores one packed entry per object.
// copy RAM to sis 6091 u191
// Correction: the sheet-14 snapshot RAM is U141, not U191.
// U142 is physically clocked by the rising edge of SEI0050 VCLK.  VCLK is a
// one-pixel level in the common-clock FPGA model, so a level enable would
// resample STARTV after synchronous PROM26 changes during that same pulse.
// Edge qualification preserves the LS74 old-D ordering of the PCB.
LS74 u142(
   .CLK(clk),
   .CEN(vclk_rise),
   .D(STARTV), // at each frame / vblank
   .PRE(1'b1),
   .CLR(1'b1),
   .Q(SDTS),
   .QN(XSDTS)
);

wire LSBLD;
wire [1:0] NC2;
reg rdclk_word_d;
wire rdclk_word_rise = RDCLK && !rdclk_word_d;

always @(posedge clk) begin
    if (rst)
        rdclk_word_d <= 1'b0;
    else
        rdclk_word_d <= RDCLK;
end

LS161 u143(
    .clk(clk),
    // U143 is physically clocked by the RDCLK rising edge. Today's RDCLK=N6M
    // caller is already a one-master-clock JTFrame enable; the explicit event
    // also preserves that physical contract if a future caller supplies a
    // stretched level.
    .CEN(rdclk_word_rise),
    .rst(1'b0),
    .CLR_n(XOBDIR),
    .LOAD_n(LSBLD),
    .ENP(1'b1),
    .ENT(1'b1),
    .D({4'b0100}),
    .Q({NC2[1:0], FDA[2:1]}),
    .RCO()
);

wire OBJEN_2;
wire OBJEN_2_RAM;
wire OBJEN_3;
wire MSBLD;
wire MSBET;
wire ILD2;
wire OVER256;
reg  over256_u141_d1;
reg  over256_u141;
wire VFIND;
wire INSCRN;

// U141's inferred FPGA BRAM adds a registered read boundary to the recovered
// descriptor schedule. The exact internal timing of the physical SIS6091 is
// still opaque; this facade compensates only the extra latency in our FPGA
// storage backend and is not a claim that the package RAM is asynchronous.
// Around U147's 255->0 terminal edge, raw OVER256 otherwise falls before the
// old U141 descriptor 255 has crossed the WR2-to-BRAM adapter. Delay that one
// schematic net across the two 48 MHz boundaries introduced by the FPGA:
//
//   boundary 1: U141 presents descriptor 255 on RDCLK falling;
//   boundary 2: U151/U152 capture the active-low WR2 edge one clock later.
//
// Hold its falling edge through the rest of RDCLK low and retire it on the
// following RDCLK rise. This matters when descriptor 255 is not visible: if
// OVER256 fell in the middle of RDCLK low, VCHECK's padding VFIND level could
// reach SORT48 before the first padding WR2 and retire a phantom slot. Rising
// OVER256 still crosses only the two added 48 MHz register boundaries.
//
// PLD24 and VCHECK observe the same compensated net and PLD24's literal
// MATCHV equation is unchanged. U147/U144/U148 retain raw OVER256 internally.
// This adds no raster delay; it restores the descriptor/list handoff inside
// the existing represented RDCLK phase.
always @(posedge clk) begin
    if (rst) begin
        over256_u141_d1 <= 1'b0;
        over256_u141    <= 1'b0;
    end else begin
        over256_u141_d1 <= OVER256;
        if (over256_u141_d1)
            over256_u141 <= 1'b1;
        else if (rdclk_word_rise)
            over256_u141 <= 1'b0;
    end
end

// Physical U146 / recovered PLD24.
PLD24 u_pld24(
   .FDA(FDA[2:1]),
   .SDTS(SDTS),
   // Physical RDCLK pin 4 is present, but the recovered JED uses it in no
   // output product term; its omission from PLD24's established port is exact.
   .DLHD(DLHD),
   .OIBDIR(OIBDIR),
   .OVER256(over256_u141),
   .INSCRN(INSCRN),
   .OBJEN_2(OBJEN_2),
   .VFIND(VFIND),
///
   .MATCHV(MATCHV), // PLD24 result; not the later SCNDDMA NOOBJ stage
   .OBJEN_3(OBJEN_3),
   .LSBLD(LSBLD),
   .XOBDIR(XOBDIR),
   .RAM2VLD(RAM2VLD),
   .MSBLD(MSBLD), // sampled by U145; it does not parallel-load U147
   .MSBET(MSBET),
   .ILD2(ILD2)
);

wire [1:0] NC;

// HVPOS decodes four 16-bit words per CPU RAM descriptor. U141 stores one
// vertical-position/control tuple per descriptor. VCHECK tests these tuples
// for each line; SORT48 limits the U151/U152 list to 48 transfers including
// padding. U153 holds CHAR/HPOS separately; SEI0060 is downstream on sheet 17.
//
// Exact U141 word: {00,OBJEN,SPR2,SPR1,VREV,HREV,INSCRN,VPD[7:0]},
// with INSCRN=ND2[8] and VPD={ND2[7:4],ND1[3:0]}. FDA3..10 select
// the 256 used entries; the two remaining physical address pins are grounded.
sis6091 u_141(
  .clk(clk),
  // FPGA BRAM capture phase; the exact physical SIS6091 write edge is not yet
  // recovered. RD_VPOS selects word 3 (zero-based) of each four-word/eight-byte
  // descriptor.
  .wr_cen(~RDCLK), //clk 31
  .wr_en(~RD_VPOS), // one U141 tuple per descriptor
  .wr_addr({2'b0, FDA[10:3]}),
  .wr_data({2'b0, OBJEN_1, SPR2_1, SPR1_1, VREVD_1, HREVD_1, ND2[8:4], ND1[3:0]}),

  // FPGA registered-read phase; do not interpret this as a recovered SIS6091
  // physical read-edge equation.
  .rd_cen(~RDCLK),
  .rd_addr({2'b0, FDA[10:3]}),
  .rd_data({NC[1:0], OBJEN_2_RAM, SPR2_2, SPR1_2, VREVD_2, ODH, INSCRN ,VPD[7:0]})
);

// U141 is retentive and the PCB refresh runs to the 256-entry terminal count.
// A former FPGA recovery experiment could terminate that DMA early, so it
// paired U141 with an epoch-valid sideband to hide the untouched old tail.
// VCHECK now follows the physical no-timeout ownership contract; expose the
// registered U141 output directly and keep OBJEN's original active-low sense.
assign OBJEN_2 = OBJEN_2_RAM;

/**
*  Obj DMA genreate FDA[10:3] addr to copy obj from cpu ram to sis6091
*/
wire TC;
wire Q_144;

// Physical chain: U144A samples U147 /TC on the RDCLK edge and drives U148B
// /PRE; U145B samples MSBLD on that edge and drives U148B /CLR. Reuse the U143
// edge event for both LS74 halves. This is identical for today's one-clock N6M
// pulse and prevents a future stretched RDCLK from sampling either D twice.

LS74 u144(
    .CLK(clk),
    .CEN(rdclk_word_rise),
    .D(TC),
    .PRE(1'b1),
    .CLR(1'b1),
    .Q(Q_144),
    .QN()
);

wire Q_145;

LS74 u145(
    .CLK(clk),
    .CEN(rdclk_word_rise),
    .D(MSBLD),
    .PRE(1'b1),
    .CLR(1'b1),
    .Q(Q_145),
    .QN()
);

wire Q_148;

// Physical sheet-14 U148B is the following 74LS74 half, used only through its
// asynchronous /PRE and /CLR pins. Keep the literal PCB form here for review:
//
// LS74 u148(
//     .CLK(clk),
//     .CEN(1'b0),
//     .D(1'b0),
//     .PRE(Q_144),
//     .CLR(Q_145),
//     .Q(Q_148),
//     .QN(OVER256)
// );
//
// Cyclone V cannot map both independent asynchronous controls into one native
// flip-flop. Quartus turns that literal block into an untimed latch loop with
// undefined power-up state. Q_144/Q_145 are master-clock-domain levels, so the
// reusable FPGA primitive preserves their live set/clear effect and stores the
// result in a reset-defined register without changing the shared LS74 model.
// Keeping the physical reference in the instance name leaves U148 explicit
// without a Toki-only wrapper around this otherwise generic accommodation.
fpga_async_set_clear #(
    .RESET_Q(1'b0)
) u148_fpga (
    .clk  (clk),
    .rst  (rst),
    .PRE_N(Q_144),
    .CLR_N(Q_145),
    .Q    (Q_148),
    .QN   (OVER256)
);

// U147 is a 74F269. /PE pin 24 is tied high; it counts up,
// MSBET drives /CEP, U148 Q drives /CET, direct RDCLK drives CP, and /TC feeds
// U144A. FDA10:3 is the 0..255 descriptor number; U143 supplies word phase
// FDA2:1, so each U147 increment represents one four-word/eight-byte descriptor.
// output fda {FDA[10:3], 2'b11} => {DMARD, MAB[15:1]}
ttl_74F269 u147(
    .clk(clk),
    // Sheet 14 U147 pin 24 (/PE) is tied high. MSBLD clocks the
    // surrounding U145/U148 control chain; it does not reload this counter.
    .PE_n(1'b1),
    .U_D(1'b1),
    .CEP_n(MSBET),
    .CET_n(Q_148),
    .CP(RDCLK), // direct sheet-14 RDCLK net
    .P(8'b0),
    .Q(FDA[10:3]),
    .TC_n(TC)
);

// U149 buffers FDA1..8 to MAB1..8. U1418 buffers FDA9/10
// to MAB9/10; the sheet straps MAB15..11=11011 and DMARD low. Both buffer
// groups are enabled while OIBDIR is low. FPGA tri-state ownership is the
// `main.v` mux `!OIBDIR ? {1'b0,6'b011011,FDA[10:1]}`. CPU RAM uses only
// MAB15:1, so 0x6c00..0x6fff are RAM word offsets (1,024x16=2 KiB), while the
// CPU map is byte 0x06d800..0x06dfff / word 0x36c00..0x36fff.

// check if sprite intersect with current line ?
// sprite is 16x16
wire OVER48;

// this SG0140 mode has no V counter bus
// input. It reconstructs the scan line internally from physical VCLK,
// VORIGIN, NV256 and the list/DMA cadence. Pin 38 receives literal raw H2;

sg0140 #(.MODE(2'b10)) u1411_sg0140_vcheck(
  .clk(clk),
  .rst(rst),
  .VPD(VPD[7:0]), // {ND2[7:4], ND1[3:0]}; ND2[8] is separate INSCRN
  .ODMARQ(ODMARQ),
  .OBUSAK(OBUSAK),
  .SDTS(SDTS),
  .VORIGIN(VORIGIN),
  .OVER256(over256_u141),
  .OVER48_IN(OVER48),
  .VREVD_2(VREVD_2), // vertical-reverse descriptor bit
  .OBJEN_3(OBJEN_3), // active-high eligibility: ~INSCRN & ~OBJEN_2
  .H2(H_POS[1]), // physical pin 38: literal raw H2
  //.SW(1'b0),
  .RDCLK(RDCLK),
  .VCLK(VCLK),
  .VREV(VREV),
  .NV256(NV256),
  //output
  .VMT(VMT[3:0]), // four-bit vertical row / VA result
  .EVNWR2(EVNWR2),
  .ODDWR2(ODDWR2),
  .OIBDIR(OIBDIR),
  .OBUSRQ(OBUSRQ),
  .VFIND_OUT(VFIND),

  // Functional ports of the other modes are not used by U1411.
  .cen(1'b0), .PIC_A(4'd0), .COL_A(4'd0), .COL_A_EN(1'b0), .MASK_A(1'b0),
  .PIC_B(4'd0), .COL_B(4'd0), .COL_B_EN(1'b0), .MASK_B(1'b0), .Q(), .ON_A(), .ON_B(),
  .VFIND_IN(1'b0), .XSDTS(1'b0), .ILD2(1'b0), .V1B(1'b0),
  .NH2(1'b0), .H2_2(1'b0), .H(5'd0), .OVER48_OUT(), .DMA2_EA(), .DMA2_OA(),
  .NOOBJ(1'b0), .OVD(5'd0), .HREV(1'b0), .CTLT1(1'b0), .CTLT2(1'b0),
  .OH(), .ADDR(), .NOOBJ_CT2()
);
//74LS244 u1413 22K
// Sheet 14: VCHECK pin 7 is buffered twice as OIBDIR and OBUSDIR, pin 6 as
// OBUSRQ, and pin 5 as VFIND; pin 8 is NC. /2OE is grounded.
// assign Y1_4 = (!OE1_n) ? A1_4 : 4'bz;  // Tri-state si OE1_n = 1
// U1413 outputs are
// {VFIND, OBUSDIR, OBUSRQ, OIBDIR}; U147 receives RDCLK directly.
//output

// Both nets are non-inverting U1413 outputs driven by the same VCHECK pin 7.
assign OBUSDIR = OIBDIR;

// SORT48's package receives these literal sheet-14 SEI0050 pins. The custom
// model now exposes the captured 16..63/two-half physical address protocol;
// FPGA registered-read compensation remains outside it in SCNDDMA.
sg0140 #(.MODE(2'b01)) u1412_sg0140_sort48(
  .clk(clk),
  .rst(rst),
  //.cen(),
  .RDCLK(RDCLK),
  .VFIND_IN(VFIND),
  .XSDTS(XSDTS),
  .ILD2(ILD2),
  .NH2(~H_POS[1]),
  .V1B(V1B),
  .H2(H_POS[1]),
  .H2_2(H_POS[1]),
  .H(H_POS[8:4]),

  .OVER48_OUT(OVER48), //Active high
  .DMA2_EA(DMA2_EA),
  .DMA2_OA(DMA2_OA),

  // Functional ports of the other modes are not used by U1412.
  .cen(1'b0), .PIC_A(4'd0), .COL_A(4'd0), .COL_A_EN(1'b0), .MASK_A(1'b0),
  .PIC_B(4'd0), .COL_B(4'd0), .COL_B_EN(1'b0), .MASK_B(1'b0), .Q(), .ON_A(), .ON_B(),
  .VPD(8'd0), .ODMARQ(1'b0), .OBUSAK(1'b0), .SDTS(1'b0), .VORIGIN(1'b0),
  .OVER256(1'b0), .OVER48_IN(1'b0), .VREVD_2(1'b0), .OBJEN_3(1'b0),
  .VCLK(1'b0), .VREV(1'b0), .NV256(1'b0),
  .VMT(), .EVNWR2(), .ODDWR2(), .OIBDIR(), .OBUSRQ(), .VFIND_OUT(),
  .NOOBJ(1'b0), .OVD(5'd0), .HREV(1'b0), .CTLT1(1'b0), .CTLT2(1'b0),
  .OH(), .ADDR(), .NOOBJ_CT2()
);

endmodule
