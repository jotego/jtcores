/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_scroll(
    input             rst, clk, pxl_cen,
    input      [15:0] hdump,
    input      [ 8:0] vdump,
    input             flip,
    output reg [14:1] idx_addr, desc_addr,
    output reg        idx_cs, desc_cs,
    input             idx_ok, desc_ok,
    input      [15:0] idx_data, desc_data,
    output     [16:2] rom_addr,
    output            rom_cs,
    input             rom_ok,
    input      [31:0] rom_data,
    output     [ 7:0] pxl,
    output reg        late
);

reg  [ 2:0] row;
reg  [ 1:0] mirror;
reg  [15:0] tile, next_tile;
wire [15:0] current;
reg         valid;
wire [11:0] column;
wire [ 9:0] code;
wire        fetch;

assign column = flip ? hdump[15:4]-12'd1 : hdump[15:4]+12'd1;
assign fetch  = pxl_cen && (hdump[3:0]==(flip ? 4'd15 : 4'd0));
assign current = fetch ? next_tile : tile;
assign code   = {current[15:14],current[7:0]};

always @(posedge clk) begin
    if (rst) begin
        idx_cs  <= 0;
        desc_cs <= 0;
        valid   <= 0;
        tile      <= 0;
        next_tile <= 0;
        late    <= 0;
    end else if (fetch) begin
        tile     <= next_tile;
        late     <= valid && (idx_cs || desc_cs);
        valid    <= 1;
        idx_addr <= {column,vdump[8:7]};
        row      <= vdump[6:4];
        idx_cs   <= 1;
        desc_cs  <= 0;
    end else if (idx_cs && idx_ok) begin
        idx_cs    <= 0;
        desc_addr <= {idx_data[10:0],row^{3{idx_data[15]}}};
        mirror    <= idx_data[15:14];
        desc_cs   <= 1;
    end else if (desc_cs && desc_ok) begin
        desc_cs <= 0;
        next_tile <= {desc_data[15:14],desc_data[13:12]^mirror,desc_data[11:0]};
    end
end

jtframe_tilemap #(
    .SIZE       ( 16 ),
    .CW         ( 10 ),
    .VA         ( 17 ),
    .MAP_HW     ( 16 ),
    .MAP_VW     (  9 ),
    .HDUMPW     ( 16 ),
    .XOR_HFLIP  (  1 ),
    .FLIP_HDUMP (  0 ),
    .FLIP_VDUMP (  0 )
) u_back(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pxl_cen    ( pxl_cen       ),
    .hdump      ( hdump         ),
    .vdump      ( vdump         ),
    .flip       ( flip          ),
    .blankn     ( 1'b1          ),
    .vram_addr  (               ),
    .code       ( code          ),
    .pal        ( current[11:8] ),
    .hflip      ( current[12]   ),
    .vflip      ( current[13]   ),
    .rom_addr   ( rom_addr      ),
    .rom_cs     ( rom_cs        ),
    .rom_ok     ( rom_ok        ),
    .rom_data   ( rom_data      ),
    .pxl        ( pxl           )
);

endmodule
