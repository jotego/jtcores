////////// char ram  //////////////////////////////////
//
// Sheet 9: U91 SIS6091 supplies the tile descriptor for each 8x8 cell.
// Bits [15:12] select the palette; bits [11:0] select the tile.
// U92 and U93 are 27512 EPROMs read at the same address, one byte each.
// A0 selects the four-pixel half-row through inverted EXH4; A1..A3
// select the row through the U518-buffered EXV bits.
// T3F loads four pixels into U94 SEI0010. Pen F is transparent.
// The acknowledged transport and cache are FPGA-only and separate from
// this schematic-facing memory and serializer wiring.
//
module scrn4(
  input                 clk,
  input                 rst,
  input                 N6M,
  input                 WRN6M,
  input                 T4H,
  input                 T8H, // retained interface; not wired on sheet 9
  input                 T3F, // SEI0050 pin 25, character serializer timing

  input          [10:1] KDA,
  input                 DMSL_S4,
  input          [15:0] MDB,

  input           [7:0] EXH,  // sheet 5 XORed horizontal coordinate
  input           [7:0] EXV,  // sheet-9 bus: raw high, U518-buffered low bits
  input                 HREV, // U94 SEI0010 pin 38

  input          [7:0]  char_rom_1_data,
  input                 char_rom_1_ok,
  output         [15:0] char_rom_1_addr,
  output                char_rom_1_cs,

  input          [7:0]  char_rom_2_data,
  input                 char_rom_2_ok,
  output         [15:0] char_rom_2_addr,
  output                char_rom_2_cs,

  output         [3:0]  char_color, //pic
  output         [3:0]  char_code   //col


);

///////// VIDEO RAM //////////
wire [15:0] ram_out;

sis6091 u_vram_ram(
  .clk(clk),

  .wr_cen(~WRN6M), // FPGA write enable phase, not a recovered SIS6091 edge
  .wr_en(~DMSL_S4), // active-low SCR4 DMA select
  //.data0(ram_do[15:0]),
  .wr_data(MDB[15:0]),
  .wr_addr(KDA[10:1]),    // KDA [1,10]

  .rd_cen(T4H),
  .rd_addr({EXV[7:3], EXH[7:3]}),
  .rd_data(ram_out[15:0])
);

// Sheet 9 wires the sheet-5 U518 EXV1/2/4 `/7` outputs to A1..A3 of both
// character ROMs. video.v folds those three T8H-buffered PCB lanes into
// EXV[2:0], while EXV[7:3] remains the raw tile-map row address. T8H itself
// does not enter this sheet; it continues to SG0140 pin 27 on sheet 10.
// Sheet 6 U652A is a permanently enabled inverting 74LS368 driver.  Its
// `EXH<4>/4` output is therefore the complement of sheet-5 EXH<4>, not an
// additional registered phase like the U518 `/7` vertical lanes.
wire EXH4_BUF_N = ~EXH[2];
wire [15:0] char_addr_next = {ram_out[11:0], EXV[2:0], EXH4_BUF_N};

// U92/U93 are independent asynchronous byte ROMs on the PCB.  The top-level
// FPGA facade packs them into one atomically acknowledged 16-bit SDRAM word;
// split the word back into the two schematic byte lanes here.  The local
// bridge rejects stale latched OKs and caches repeated rows to meet the fixed
// four-pixel serializer deadline, while this module keeps its sheet-9 ports.
wire [15:0] char_data_hold;
wire [15:0] char_rom_addr;
wire        char_rom_cs;
wire [15:0] char_rom_data = {char_rom_2_data, char_rom_1_data};
wire        char_rom_ok = char_rom_1_ok && char_rom_2_ok;

assign char_rom_1_addr = char_rom_addr;
assign char_rom_2_addr = char_rom_addr;
assign char_rom_1_cs = char_rom_cs;
assign char_rom_2_cs = char_rom_cs;

jtframe_rom_pair_cache #(
  .ADDR_W (16),
  .DATA_W (16),
  .INDEX_W(11)
) u_char_rom_bridge (
  .clk       (clk),
  .rst       (rst),
  .cen       (~N6M),
  .addr      (char_addr_next),
  .q         (char_data_hold),

  .rom_data  (char_rom_data),
  .rom_ok    (char_rom_ok),
  .rom_addr  (char_rom_addr),
  .rom_cs    (char_rom_cs)
);

wire [1:0] NC;

sei0010bu sei0010bu_u(
  .clk(clk),
  .rst(rst),
  .cen(N6M),
  .load(T3F), // load four pixels in parallel
  .rev(HREV),
  .rom_data({8'b0, char_data_hold}),
  .color({NC[1:0], char_color})
);

// Palette-select nibble of the tile descriptor.
assign char_code = ram_out[15:12];

endmodule
