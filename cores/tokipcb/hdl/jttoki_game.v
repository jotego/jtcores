//Toki MiSTer
//Copyright (C) 2023 Solal Jacob

//This program is free software: you can redistribute it and/or modify
//it under the terms of the GNU General Public License as published by
//the Free Software Foundation, either version 3 of the License, or
//(at your option) any later version.

//This program is distributed in the hope that it will be useful,
//but WITHOUT ANY WARRANTY; without even the implied warranty of
//MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//GNU General Public License for more details.

//You should have received a copy of the GNU General Public License
//along with this program.  If not, see <http://www.gnu.org/licenses/>.

////////// toki game main module /////////////////////
//
// This is Toki main module that init and wire :
//  - main module
//  - video module
//  - sound module
module jttoki_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
  );

reg [2:0] video_phase = 3'd0;
reg P6M, N6M;

// Export the same settled RGB sample apertures as the original JTFrame
// integration. The display backend consumes these enables. The schematic
// raster and color pipeline continue to use undelayed P6M and N6M.
reg [2:0] sample_p = 3'b000;
reg [2:0] sample_n = 3'b000;

always @(posedge clk) begin
    // Board 6 MHz phases, separated by four 48 MHz cycles. Keep these
    // free-running and registered at the original divider's 0/4 counts.
    video_phase <= video_phase + 3'd1;
    P6M <= video_phase == 3'd0;
    N6M <= video_phase == 3'd4;
    sample_p <= {sample_p[1:0], P6M};
    sample_n <= {sample_n[1:0], N6M};
end

assign pxl_cen  = sample_p[2];
assign pxl2_cen = sample_p[2] | sample_n[2];

wire  [8:0] hpos;
wire  [8:0] vpos;

assign debug_view = 0;
assign sample     = 0;
assign dip_flip   = 0;

wire HBLB;
wire INT_T;

wire S1MASK;
wire S2MASK;
wire OBJMASK;
wire S4MASK;
wire PRIOR_A;
wire PRIOR_B;
wire HREV;
wire VREV;
wire [12:1] KDA;
wire [17:1] MAB;
wire [15:0] MDB_RAM_OUT;
wire [15:0] MDB_CPU_OUT;
wire MWRLB, MRDLB;
wire DMSL_S1, DMSL_S2, DMSL_S4, DMSL_GL;
wire RST_S1H, SEL_S1H, RST_S1Y, SEL_S1Y;
wire RST_S2H, SEL_S2H, RST_S2Y, SEL_S2Y;
wire WRN6M;
wire MUSIC;
wire N1H;
wire BUSAK;
wire OBUSDIR;
wire OBUSRQ;
wire ODMARQ;
wire OIBDIR;

wire [10:1] FDA;

//////// MAIN ////////////
//
//
// main module
// - 68k cpu
// - cpu ram & video ram
// - scroll latch
// - sound latch
//
toki_main  u_main(
  .rst(rst),

  // Clock
  .clk(clk),
  .P6M(P6M),
  .N6M(N6M),

  // Video
  .HBLB(HBLB),
  .INT_T(INT_T),
  .hpos(hpos),

  // Input
  .start_button(cab_1p[1:0]),
  .joystick1(joystick1),
  .joystick2(joystick2),

  // DIP switches
  .dipsw(dipsw),
  .dip_pause(dip_pause),
  .service(service),

  // 68K rom
  .cpu_rom_addr(cpu_rom_addr),
  .cpu_rom_cs(cpu_rom_cs),
  .cpu_rom_ok(cpu_rom_ok),
  .cpu_rom_data(cpu_rom_data),

  //Sound latch
  .MUSIC(MUSIC),

  .S1MASK(S1MASK),
  .S2MASK(S2MASK),
  .OBJMASK(OBJMASK),
  .S4MASK(S4MASK),
  .PRIOR_A(PRIOR_A),
  .PRIOR_B(PRIOR_B),
  .HREV(HREV),
  .VREV(VREV),

  .KDA(KDA),
  .MAB(MAB),
  .MDB_RAM_OUT(MDB_RAM_OUT),
  .MDB_CPU_OUT(MDB_CPU_OUT),
  .SEI0100_MDB_IN(SEI0100_MDB_IN),
  .MWRLB(MWRLB),
  .MRDLB(MRDLB),
  .DMSL_S1(DMSL_S1),
  .DMSL_S2(DMSL_S2),
  .DMSL_S4(DMSL_S4),
  .DMSL_GL(DMSL_GL),

  .RST_S1H(RST_S1H),
  .SEL_S1H(SEL_S1H),
  .RST_S1Y(RST_S1Y),
  .SEL_S1Y(SEL_S1Y),
  .RST_S2H(RST_S2H),
  .SEL_S2H(SEL_S2H),
  .RST_S2Y(RST_S2Y),
  .SEL_S2Y(SEL_S2Y),

  .WRN6M(WRN6M),

  .BUSAK(BUSAK),
  .OBUSDIR(OBUSDIR),
  .OBUSRQ(OBUSRQ),
  .ODMARQ(ODMARQ),
  .OIBDIR(OIBDIR),
  .FDA(FDA)
);

// The FPGA packs the two same-address U92/U93 EPROM bytes into one
// acknowledged 16-bit SDRAM word and preserves the byte lanes at SCR4.
wire  [7:0] char_rom_1_data = char_rom_data[7:0];
wire  [7:0] char_rom_2_data = char_rom_data[15:8];
wire        char_rom_1_ok   = char_rom_ok;
wire        char_rom_2_ok   = char_rom_ok;
wire [15:0] char_rom_1_addr;
wire [15:0] char_rom_2_addr;
wire        char_rom_1_cs;
wire        char_rom_2_cs;

assign char_rom_addr = char_rom_1_addr;
assign char_rom_cs   = char_rom_1_cs | char_rom_2_cs;

//////// VIDEO ////////////
//
// video module
// - char, tile & obj drawing
// - vga sync
//
toki_video u_video(
  .clk(clk),
  .rst(rst),
  .P6M(P6M),
  .N6M(N6M),

  // Video signal
  .HS(HS),
  .VS(VS),
  .LHBL(LHBL),
  .LVBL(LVBL),
  .hpos(hpos),
  .vpos(vpos),
  .N1H(N1H),
  .gfx_en(gfx_en),

  .r(red),
  .g(green),
  .b(blue),

  //CHAR ROM
  .char_rom_1_data(char_rom_1_data),
  .char_rom_1_ok(char_rom_1_ok),
  .char_rom_1_addr(char_rom_1_addr),
  .char_rom_1_cs(char_rom_1_cs),

  .char_rom_2_data(char_rom_2_data),
  .char_rom_2_ok(char_rom_2_ok),
  .char_rom_2_addr(char_rom_2_addr),
  .char_rom_2_cs(char_rom_2_cs),
  //OBJ ROM
  .obj_rom_1_data(obj_rom_1_data),
  .obj_rom_1_ok(obj_rom_1_ok),
  .obj_rom_1_addr(obj_rom_1_addr),
  .obj_rom_1_cs(obj_rom_1_cs),

  .obj_rom_2_data(obj_rom_2_data),
  .obj_rom_2_ok(obj_rom_2_ok),
  .obj_rom_2_addr(obj_rom_2_addr),
  .obj_rom_2_cs(obj_rom_2_cs),
  // BK1
  .bk1_rom_data(bk1_rom_data),
  .bk1_rom_ok(bk1_rom_ok),
  .bk1_rom_addr(bk1_rom_addr),
  .bk1_rom_cs(bk1_rom_cs),
  // BK2
  .bk2_rom_data(bk2_rom_data),
  .bk2_rom_ok(bk2_rom_ok),
  .bk2_rom_addr(bk2_rom_addr),
  .bk2_rom_cs(bk2_rom_cs),
  // PROM 26
  .prom_26_data(prom_26_data),
  .prom_26_addr(prom_26_addr),
  // PROM 27
  .prom_27_data(prom_27_data),
  .prom_27_addr(prom_27_addr),

  .HBLB(HBLB),
  .INT_T(INT_T),

  .S1MASK(S1MASK),
  .S2MASK(S2MASK),
  .OBJMASK(OBJMASK),
  .S4MASK(S4MASK),
  .PRIOR_A(PRIOR_A),
  .PRIOR_B(PRIOR_B),
  .HREV(HREV),
  .VREV(VREV),

  .KDA(KDA),
  .MAB(MAB),
  .MDB_RAM_OUT(MDB_RAM_OUT),
  .MDB_CPU_OUT(MDB_CPU_OUT),

  .DMSL_S1(DMSL_S1),
  .DMSL_S2(DMSL_S2),
  .DMSL_S4(DMSL_S4),
  .DMSL_GL(DMSL_GL),

  .RST_S1H(RST_S1H),
  .SEL_S1H(SEL_S1H),
  .RST_S1Y(RST_S1Y),
  .SEL_S1Y(SEL_S1Y),
  .RST_S2H(RST_S2H),
  .SEL_S2H(SEL_S2H),
  .RST_S2Y(RST_S2Y),
  .SEL_S2Y(SEL_S2Y),

  .WRN6M(WRN6M),
  .BUSAK(BUSAK),
  .OBUSDIR(OBUSDIR),
  .OBUSRQ(OBUSRQ),
  .ODMARQ(ODMARQ),
  .OIBDIR(OIBDIR),
  .FDA(FDA)
);

//////// SOUND ////////////
//
// sound module
// seibu sound system:
// - z80
// - sei80bu z80 rom decypher
// - oki6295 / pcm
// - ym3812 / fm
// - coin input
wire SRDB, SWRB;
wire SEL6295;
// Physical SEI0100 coin-meter outputs retained as schematic landmarks.  The
// JTFrame game wrapper has no cabinet counter pins, so these end here.
wire COUNTER1;
wire COUNTER2;
wire CS3812;
wire CLK_3_6;
wire PRCLK1;
wire SA_0;
wire [7:0] SD_OUT;

wire [7:0] MUSIC1_SD_IN;

wire  IRQ3812;

music1 u_music1(
  .clk(clk),
  .rst(rst),
  .CLK_3_6(CLK_3_6),
  .CS3812(CS3812),
  .SA_0(SA_0),
  .SD_OUT(SD_OUT),
  .SD_IN(MUSIC1_SD_IN),
  .IRQ3812(IRQ3812),
  .PRCLK1(PRCLK1),
  .SRDB(SRDB),
  .SWRB(SWRB),
  .SEL6295(SEL6295),
  ////
  .snd(snd),
  .fxlevel(dip_fxlevel),

  .pcm_rom_addr(pcm_rom_addr),
  .pcm_rom_data(pcm_rom_data),
  .pcm_rom_ok(pcm_rom_ok),
  .pcm_rom_cs(pcm_rom_cs)
);


// Physical PLD23 bank-ROM select retained for schematic/debug correlation.
// The local FPGA BRAM is always available and therefore has no external CS.
wire bank_rom_cs_n;
wire [7:0] SEI0100_MDB_IN;

music2 u_music2(
  .clk(clk),
  .rst(rst),

  .SRDB(SRDB),
  .SWRB(SWRB),

  .SEL6295(SEL6295),

  .N1H(N1H),
  .N6M(N6M),

  .MUSIC(MUSIC),
  .MWRLB(MWRLB),
  .MRDLB(MRDLB),
  .MAB(MAB[3:1]),
  .MDB_CPU_OUT(MDB_CPU_OUT[7:0]),
  .MDB_IN(SEI0100_MDB_IN[7:0]),
  .IRQ3812(IRQ3812),
  .COIN1(coin[0]),
  .COIN2(coin[1]),

  .COUNTER1(COUNTER1),
  .COUNTER2(COUNTER2),
  .CS3812(CS3812),

  .CLK_3_6(CLK_3_6),
  .PRCLK1(PRCLK1),
  .SA_0(SA_0),
  .SD_OUT(SD_OUT),
  .MUSIC1_SD_IN(MUSIC1_SD_IN),
  ////////////////////////////////
  .oki_cen(oki_cen),

  .z80_rom_data(z80_rom_data),
  .z80_rom_addr(z80_rom_addr),

  .bank_rom_data(bank_rom_data),
  .bank_rom_addr(bank_rom_addr),
  .bank_rom_cs_n(bank_rom_cs_n)
);

endmodule
