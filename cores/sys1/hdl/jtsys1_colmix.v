/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// Layer mixer. The lookup PROM (PR5317) takes the priority bits of both
// tilemaps and the transparency of the three layers.
// PROM bits 1:0 select the layer: 0 sprites, 1 fixed tilemap, 2 scroll
// PROM bits 3:2 control the mixer collision: bit 2 low records a collision
// for the sprite in the bank given by bit 3
// The palette RAM output addresses three colour PROMs (System 2)
//
// From the 171-5303 schematics (Choplifter sheet 6):
// - PROM A7 is PLYCHG (8255 PB5)
// - The PROM is disabled during horizontal blanking (H8) and while the CPU
//   accesses the palette RAM. Its outputs are then pulled high, so the
//   palette RAM takes the CPU address and no collision is recorded. During a
//   CPU write, the RAM output is disabled (/OE = CPU /RD) and the LS245 drives
//   the palette data bus with the CPU data, so the output latch takes the
//   written value. The same circuit is on the System 1 board (Star Jacker
//   834-5191 sheet D-7/9: LS157 IC124, LS245 IC150). Palette writes during
//   the active display show as short dots of the written colour
// - KILL (screen blank) only clears the RGB output latches
// - The DACs are binary ladders (2k, 1k, 500, 250 ohm), linear, so the
//   4-bit PROM outputs go straight to the framework
// - Pipeline, all on the 10 MHz edge (/10MA): palette address register
//   (IC54/IC45 LS174), palette RAM output latch (IC21 LS273) and colour PROM
//   output latch (IC15/IC9 LS174, cleared by /BLANK). The layer pixels and the
//   lookup PROM are asynchronous: the RGB output comes two edges after the
//   palette address is latched
module jtsys1_colmix(
    input             rst,
    input             clk,
    input             pxl_cen,   // 10 MHz
    input             hvis,      // H8 low, aligned with the layer pixels
    input             blank,     // KILL
    input             plychg,
    input             pal_cpu,   // CPU access to the palette RAM
    input             pal_we,    // CPU write to the palette RAM
    input       [7:0] cpu_dout,
    input             palram,    // palette RAM gives BBGGGRRR (System 1 without colour PROMs)
    input      [10:0] cpu_addr,

    input      [10:0] fg_pxl,
    input      [10:0] bg_pxl,
    input       [8:0] obj_pxl,

    output      [7:0] lut_addr,
    input       [3:0] lut_data,
    output reg [10:0] prd_addr,
    input       [7:0] prd_data,
    output reg  [7:0] cpal_addr,
    input       [3:0] rpal_data,
    input       [3:0] gpal_data,
    input       [3:0] bpal_data,

    // mixer collision, CPU side
    input       [5:0] col_addr,
    input             col_clr,
    input             col_sumclr,
    output            col_dout,
    output reg        col_sum,

    output reg  [3:0] red,
    output reg  [3:0] green,
    output reg  [3:0] blue,
    input       [3:0] gfx_en
);

wire [10:0] fg, bg;
wire [ 8:0] obj;
wire        prom_en;
reg  [63:0] mix;
reg         blank_l, cpu_wr;
reg  [ 7:0] cpu_wd;

assign fg       = gfx_en[0] ? fg_pxl  : 11'd0;
assign bg       = gfx_en[1] ? bg_pxl  : 11'd0;
assign obj      = gfx_en[3] ? obj_pxl :  9'd0;
assign lut_addr = { plychg, bg[10:9], bg[2:0]==0, fg[10:9], fg[2:0]==0, obj[3:0]==0 };
assign prom_en  = hvis & ~pal_cpu;
assign col_dout = mix[col_addr];

always @(posedge clk) if( pxl_cen ) begin
    // palette address register
    cpu_wr <= pal_cpu & pal_we;
    cpu_wd <= cpu_dout;
    if( !prom_en ) begin
        prd_addr <= cpu_addr;
    end else case( lut_data[1:0] )
        0:       prd_addr <= { 2'b00, obj      };
        1:       prd_addr <= { 2'b01, fg[ 8:0] };
        default: prd_addr <= { 2'b10, bg[ 8:0] };
    endcase
    // palette RAM latch
    cpal_addr <= cpu_wr ? cpu_wd : prd_data;
    blank_l   <= blank;
    // colour PROM latch, cleared by KILL. System 1 boards use the palette
    // RAM data directly through resistor ladders (3 bits red and green,
    // 2 bits blue), scaled here to 4 bits
    if( blank_l ) begin
        red   <= 0;
        green <= 0;
        blue  <= 0;
    end else if( palram ) begin
        red   <= { cpal_addr[2:0], cpal_addr[2] };
        green <= { cpal_addr[5:3], cpal_addr[5] };
        blue  <= { cpal_addr[7:6], cpal_addr[7:6] };
    end else begin
        red   <= rpal_data;
        green <= gpal_data;
        blue  <= bpal_data;
    end
end

always @(posedge clk) begin
    if( rst ) begin
        mix     <= 0;
        col_sum <= 0;
    end else begin
        if( col_clr    ) mix[col_addr] <= 0;
        if( col_sumclr ) col_sum <= 0;
        if( pxl_cen && prom_en && !lut_data[2] ) begin
            mix[ { lut_data[3], obj[8:4] } ] <= 1;
            col_sum <= 1;
        end
    end
end

endmodule
