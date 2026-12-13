/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_obj(
    input         rst, clk, pxl_cen, line_start, active, read_line, flip,
    input  [ 8:0] vrender,
    input  [ 7:0] xpos,
    output [ 7:0] attr_addr,
    input  [ 7:0] attr_data,
    output [15:2] rom_addr,
    output        rom_cs,
    input  [31:0] rom_data,
    input         rom_ok,
    output [ 7:0] pixel
);

wire [ 8:0] scan_addr;
wire [ 7:0] buf_addr, buf_data, line_pixel;
wire [ 8:0] render_y;
wire [ 2:0] step;
wire        scan_cen, draw, busy, buf_we;
wire [13:0] draw_addr;
wire [31:0] planes;
reg  [ 7:0] tile, attr, y, x;
reg         read_valid;
wire [ 7:0] ysub = render_y[7:0] - y;
wire        enabled = buf_addr[7] ? attr[6] : attr[7];

assign attr_addr = {~scan_addr[8:3], scan_addr[1:0]};
assign rom_addr  = {draw_addr[13:5], draw_addr[3:0], draw_addr[4]};
assign pixel     = read_valid ? line_pixel : 8'h0f;

always @(posedge clk) if (pxl_cen) read_valid <= read_line;

always @(posedge clk) begin
    if (scan_cen && !busy) begin
        case (step)
            3'd0: tile <= attr_data;
            3'd1: attr <= attr_data;
            3'd2: y    <= ~attr_data;
            3'd3: x    <= attr_data;
            default: ;
        endcase
    end
end

genvar p;
generate
    for (p=0; p<4; p=p+1) begin : gen_sprite_planes
        assign planes[   p] = rom_data[11-p];
        assign planes[ 4+p] = rom_data[27-p];
        assign planes[ 8+p] = rom_data[15-p];
        assign planes[12+p] = rom_data[31-p];
        assign planes[16+p] = rom_data[ 3-p];
        assign planes[20+p] = rom_data[19-p];
        assign planes[24+p] = rom_data[ 7-p];
        assign planes[28+p] = rom_data[23-p];
    end
endgenerate

jtframe_objscan #(
    .OBJW ( 6 ),
    .STW  ( 3 )
) u_scan(
    .clk       ( clk                          ),
    .hs        ( line_start                   ),
    .blankn    ( active                       ),
    .vrender   ( vrender ^ {1'b0, {8{flip}}}  ),
    .vlatch    ( render_y                     ),
    .cen       ( scan_cen                     ),
    .draw_step ( step == 3'd4                 ),
    .skip      ( 1'b0                         ),
    .inzone    ( ysub[7:4] == 0 && |attr[7:6] ),
    .hsize     ( 3'd0                         ),
    .haddr     (                              ),
    .hsub      (                              ),
    .hcnt_nx   (                              ),
    .hflip     ( 1'b0                         ),
    .dr_busy   ( busy                         ),
    .dr_draw   ( draw                         ),
    .addr      ( scan_addr                    ),
    .step      ( step                         )
);

jtframe_draw #(
    .AW ( 8 ),
    .CW ( 9 )
) u_draw(
    .rst      ( rst                ),
    .clk      ( clk                ),
    .draw     ( draw               ),
    .busy     ( busy               ),
    .code     ( {attr[3], tile}    ),
    .xpos     ( x                  ),
    .ysub     ( ysub[3:0]          ),
    .trunc    ( 2'd0               ),
    .hzoom    ( 6'd0               ),
    .hz_keep  ( 1'b0               ),
    .hflip    ( attr[4]            ),
    .vflip    ( attr[5]            ),
    .pal      ( {attr[1:0], 2'b10} ),
    .rom_addr ( draw_addr          ),
    .rom_cs   ( rom_cs             ),
    .rom_ok   ( rom_ok             ),
    .rom_data ( planes             ),
    .buf_addr ( buf_addr           ),
    .buf_we   ( buf_we             ),
    .buf_din  ( buf_data           )
);

jtframe_obj_buffer #(
    .AW    ( 8  ),
    .ALPHA ( 15 )
) u_line(
    .clk     ( clk                  ),
    .LHBL    ( ~line_start          ),
    .flip    ( 1'b0                 ),
    .wr_data ( buf_data             ),
    .wr_addr ( buf_addr             ),
    .we      ( buf_we && enabled    ),
    .rd_addr ( xpos ^ {8{flip}}     ),
    .rd      ( pxl_cen && read_line ),
    .rd_data ( line_pixel           )
);

endmodule
