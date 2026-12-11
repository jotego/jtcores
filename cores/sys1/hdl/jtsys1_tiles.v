/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// System 2 tilemaps (315-5049 + 315-5025 x3)
// 8 VRAM pages of 32x32 tiles, 2 bytes per tile:
//   code = { D15, D10-D0 }, colour = D12-D5 (D12-D11 are the priority bits)
// Fixed layer: page 0
// Scroll layer: 2x2 pages selected by the bytes at 740,742,744,746 of page 0
// Scroll registers: Y at 7BA, X at 7C0/7C1 of page 0 (784 and 7F6 in flip)
//
// The tilemap chip reads VRAM in real time, time-multiplexing the fixed layer,
// the scroll layer and the registers. Here the three readers share the
// video port of the VRAM in turns.
// Pixel format: { colour[7:0], pen[2:0] }
//
// Flip: on the PCB the counters count down from 0FF (H) and DF (V), so the
// chips see ~H and DF-V. The jtframe tile modules invert H and V with their
// flip input; V is moved by 20h so that the inverted value is DF-V.
// The half-pixel scroll phase is inverted too (see tsum)
module jtsys1_tiles(
    input             rst,
    input             clk,
    input             pxl_cen,   // 10 MHz, 512-pixel grid
    input             cen,       // 5 MHz, 256-pixel grid
    input             start,     // line start
    input             hs,
    input             flip,
    input             rowscr,    // row scroll (Choplifter, UFO Senshi)
    input             sys1,      // System 1: two VRAM pages
    input       [8:0] vdump,
    input       [8:0] vrender,
    input       [8:0] hdump,     // 256-pixel grid

    output reg [13:1] vrd_addr,
    input      [15:0] vrd_data,

    output     [16:2] fg_addr,
    output            fg_cs,
    input      [31:0] fg_data,
    input             fg_ok,

    output     [16:2] bg_addr,
    output            bg_cs,
    input      [31:0] bg_data,
    input             bg_ok,

    output reg [10:0] fg_pxl,
    output reg [10:0] bg_pxl,
    input       [7:0] debug_bus
);

// The 315-5049 reads the registers at addresses taken from the counters,
// so the scroll registers move when the counters run backwards (flip):
// Y at 7BA (784 flipped), X at 7C0/7C1 (7F6/7F7 flipped)
// With row scroll, each 8-line screen row has its own X value at
// 7C0+2*row (7FE-2*row flipped), as in MAME
localparam [12:0] PAGE_REG = 13'h3A0, // byte 740
                  YSCR_REG = 13'h3DD, // byte 7BA
                  XSCR_REG = 13'h3E0, // bytes 7C0/7C1
                  YSCR_FLP = 13'h3C2, // byte 784
                  XSCR_FLP = 13'h3FB, // bytes 7F6/7F7
                  // System 1: page 1 holds the fixed layer, page 0 the
                  // scroll layer. Y at FBD (high byte), X at FFC/FFD
                  YSCR_S1  = 13'h7DE,
                  XSCR_S1  = 13'h7FE;
// The tile engines output pixels 9 pixels after their hdump input.
// The H counter runs 1C0-1FF in the blanking, so the count wraps to 0
// for the first tile fetch
localparam [8:0] HOFFSET = 9'd9;

reg  [ 1:0] slot, slot_l;
reg  [ 2:0] rcnt, rcnt_l;
reg  [ 2:0] pg_s[0:3], pg[0:3];
reg  [ 7:0] yscr_s, yscr;
reg  [ 9:0] xscr_s, xscr;
reg  [15:0] fg_v, bg_v;
wire [ 9:0] fg_vaddr;
wire [11:0] bg_vaddr;
wire [ 8:0] scrx, hfix;
wire [ 9:0] tsum;
wire [11:0] bg_full;
wire [10:0] fg_raw, bg_raw;
reg  [10:0] bg_l;
wire [ 2:0] bg_page;
wire [ 8:0] vfl;
wire [12:0] xscr_addr;

// MAME: bgx = ((x - xscroll)/2) & 0x1ff with xscroll = reg - 512 + 10
// t = 502 - reg; bgx = (x + t)>>1. When t is odd, the stream in the
// 256-pixel grid is advanced by half a pixel
// In flip, the half-pixel step goes the other way: one more step of scroll
// and the delayed stream give the stream one dot earlier
// System 1: MAME's xscroll = reg + 28 gives t = 996 - reg. Gardia, which
// scrolls one dot per frame with ground sprites on the scroll layer, matches
// MAME pixel by pixel with 996 (997 drew the layer one dot off the sprites,
// which looks like a one-frame lag when the layer moves one dot per frame)
assign tsum    = (sys1 ? 10'd996 - xscr : 10'd502 - { 1'b0, xscr[8:0] }) + { 9'd0, flip };
assign scrx    = tsum[9:1];
assign hfix    = hdump + HOFFSET;
assign bg_page = sys1 ? 3'd0 : pg[{ bg_vaddr[11], bg_vaddr[5] }];
assign bg_raw  = { bg_full[11:4], bg_full[2:0] };
assign vfl     = flip ? vdump + 9'h20 : vdump;
// the register is read during the line before it is used
assign xscr_addr = sys1    ? XSCR_S1 :
                   !rowscr ? (flip ? XSCR_FLP : XSCR_REG) :
                   flip ? 13'h3FF - { 8'd0, vrender[7:3] } : XSCR_REG + { 8'd0, vrender[7:3] };

// VRAM time multiplexing: fixed layer, scroll layer and registers
always @(posedge clk) begin
    if( rst ) begin
        slot <= 0;
        rcnt <= 0;
    end else begin
        slot   <= slot==2 ? 2'd0 : slot+2'd1;
        slot_l <= slot;
        if( slot==2 ) rcnt_l <= rcnt; // register whose address is being set
        case( slot )
            0: vrd_addr <= { 2'd0, sys1, fg_vaddr };
            1: vrd_addr <= { bg_page, bg_vaddr[10:6], bg_vaddr[4:0] };
            2: begin
                rcnt <= rcnt==5 ? 3'd0 : rcnt+3'd1;
                case( rcnt )
                    0,1,2,3: vrd_addr <= PAGE_REG + {11'd0,rcnt[1:0]};
                    4:       vrd_addr <= sys1 ? YSCR_S1 : flip ? YSCR_FLP : YSCR_REG;
                    default: vrd_addr <= xscr_addr;
                endcase
            end
            default:;
        endcase
        // data arrive two clocks after setting the address
        case( slot_l )
            1: fg_v <= vrd_data; // address set in slot 0
            2: bg_v <= vrd_data;
            0: case( rcnt_l )
                0,1,2,3: pg_s[rcnt_l[1:0]] <= vrd_data[2:0];
                4:       yscr_s <= sys1 ? vrd_data[15:8] : vrd_data[7:0];
                default: xscr_s <= vrd_data[9:0];
            endcase
            default:;
        endcase
    end
end

// registers apply from the start of the line
always @(posedge clk) begin
    if( start ) begin
        pg[0] <= pg_s[0];
        pg[1] <= pg_s[1];
        pg[2] <= pg_s[2];
        pg[3] <= pg_s[3];
        yscr  <= yscr_s;
        xscr  <= xscr_s;
    end
end

// half-pixel scroll: both layers are delayed by one dot (512-pixel grid)
// unless the scroll value requires the earlier phase
always @(posedge clk) if( pxl_cen ) begin
    bg_l   <= bg_raw;
    fg_pxl <= fg_raw;
end

always @* bg_pxl = (tsum[0]^flip) ? bg_raw : bg_l;

jtframe_tilemap #(
    .SIZE       ( 8         ),
    .VA         ( 10        ),
    .CW         ( 12        ),
    .PW         ( 11        ),
    .BPP        ( 3         ),
    .MAP_HW     ( 8         ),
    .MAP_VW     ( 8         ),
    .FLIP_MSB   ( 0         ),
    .XOR_HFLIP  ( 1         ),
    .HJUMP      ( 0         )
) u_fg(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( cen       ),
    .vdump      ( vfl       ),
    .hdump      ( hfix      ),
    .blankn     ( 1'b1      ),
    .flip       ( flip      ),
    .vram_addr  ( fg_vaddr  ),
    .code       ( { fg_v[15], fg_v[10:0] } ),
    .pal        ( fg_v[12:5]),
    .hflip      ( 1'b0      ),
    .vflip      ( 1'b0      ),
    .rom_addr   ( fg_addr   ),
    .rom_data   ( { fg_data[7:0], fg_data[15:8], fg_data[23:16] } ),
    .rom_cs     ( fg_cs     ),
    .rom_ok     ( fg_ok     ),
    .pxl        ( fg_raw    )
);

jtframe_scroll #(
    .SIZE       ( 8         ),
    .VA         ( 12        ),
    .CW         ( 12        ),
    .PW         ( 12        ),
    .MAP_HW     ( 9         ),
    .MAP_VW     ( 9         ),
    .XOR_HFLIP  ( 1         ),
    .HJUMP      ( 0         )
) u_bg(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( cen       ),
    .hs         ( hs        ),
    .vdump      ( vfl       ),
    .hdump      ( hfix      ),
    .blankn     ( 1'b1      ),
    .flip       ( flip      ),
    .scrx       ( scrx      ),
    .scry       ( { 1'b0, yscr } ),
    .vram_addr  ( bg_vaddr  ),
    .code       ( { bg_v[15], bg_v[10:0] } ),
    .pal        ( bg_v[12:5]),
    .hflip      ( 1'b0      ),
    .vflip      ( 1'b0      ),
    .rom_addr   ( bg_addr   ),
    .rom_data   ( { 8'd0, bg_data[7:0], bg_data[15:8], bg_data[23:16] } ),
    .rom_cs     ( bg_cs     ),
    .rom_ok     ( bg_ok     ),
    .pxl        ( bg_full   )
);

endmodule
