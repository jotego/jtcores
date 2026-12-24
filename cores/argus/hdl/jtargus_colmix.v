/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_colmix(
    input             rst, clk, pxl_cen,
    input             lhbl, lvbl,
    output reg        LHBL, LVBL,
    input      [ 7:0] fix_pxl, back_pxl, scr_pxl, obj_pxl,
    input             scr_en,
    output     [ 9:0] color_addr,
    output     [ 6:0] shade_addr,
    input      [15:0] color_data, shade_data,
    output reg [ 3:0] red, green, blue,
    input      [ 3:0] gfx_en
);

wire        obj_en, bg_en, enabled;
wire [ 7:0] text, tile;
wire [11:0] rgb, background, magnitude;
reg         show_obj, show_map, behind, opaque, hblank_l, vblank_l;
reg  [ 6:0] shade;

assign text        = gfx_en[0] ? fix_pxl : 8'hff;
assign tile        = gfx_en[2] ? scr_pxl : 8'hff;
assign enabled     = scr_en && gfx_en[2];
assign shade_addr  = shade;
assign obj_en      = show_obj && !color_addr[9] && !(color_addr[8] && behind);
assign bg_en       = (!(obj_en && opaque) || shade_data[11]) && (show_map || |color_addr[9:8]);
assign background  = {color_data[7:0],color_data[15:12]};
assign magnitude   = {shade_data[7:0],shade_data[15:12]};

always @(posedge clk) begin
    if (pxl_cen) begin
        show_obj <= gfx_en[3];
        show_map <= gfx_en[1];
        behind   <= obj_pxl[7];
        opaque   <= obj_pxl[3:0]!=4'hf;
        shade    <= obj_pxl[6:0];
        hblank_l <= lhbl;
        vblank_l <= lvbl;
        LHBL     <= hblank_l;
        LVBL     <= vblank_l;
        {red,green,blue} <= hblank_l && vblank_l ? rgb : 12'd0;
    end
end

jtargus_priority u_priority(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .map_addr   ( back_pxl   ),
    .tile_addr  ( tile       ),
    .text_addr  ( text       ),
    .tile_valid ( enabled    ),
    .cpu_cs     ( 1'b0       ),
    .cpu_addr   ( 10'd0      ),
    .pal_valid  (            ),
    .pal_addr   ( color_addr )
);

jtargus_adder u_mix(
    .background ( background       ),
    .magnitude  ( magnitude        ),
    .subtract   ( shade_data[10:8] ),
    .bg_en      ( bg_en            ),
    .obj_en     ( obj_en           ),
    .px         ( rgb              )
);

endmodule
