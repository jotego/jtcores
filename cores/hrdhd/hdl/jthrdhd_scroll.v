/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_scroll(
    input                    rst, clk, draw, flip,
    input       signed [12:0] xpos,
    input              [ 7:0] raster_y, yscroll,
    input              [ 1:0] page,
    input              [ 3:0] column,
    input              [ 2:0] bank,
    output                    busy,
    output             [12:0] vram_addr,
    input              [ 7:0] vram_data,
    output             [16:1] rom_addr,
    output                    rom_cs,
    input                     rom_ok,
    input              [31:0] rom_data,
    output             [ 7:0] buf_addr, buf_data,
    output                    buf_we
);

localparam [2:0] IDLE=0, PRIME=1, MAP_SETTLE=2, MAP_CODE=3, MAP_ATTR=4,
                 ROW=5, SHIFT=6;
reg  [2:0] state;
reg  [4:0] dot;
reg  [7:0] tile;
wire [9:0] map_addr;
wire       advance = state==PRIME ||
                     (state==ROW   && (dot==5'd0  || rom_ok)) ||
                     (state==SHIFT && (dot!=5'd16 || rom_ok));
wire [3:0] pixel = dot[3:0] - 4'd9;
wire signed [12:0] source_x = xpos + $signed({9'd0, pixel});
wire signed [12:0] screen_x = flip ? 13'sd383 - source_x : source_x;
wire [31:0] planes;

genvar p, x;
generate
    for (p=0; p<4; p=p+1) begin : gen_plane
        for (x=0; x<8; x=x+1) begin : gen_pixel
            assign planes[p*8+x] = rom_data[p*8+7-x];
        end
    end
endgenerate

assign busy      = state != IDLE;
assign vram_addr = {page, map_addr[4:0], map_addr[9:5], state != MAP_CODE};
assign buf_addr  = screen_x[7:0];
assign buf_we    = state == SHIFT && advance && screen_x[12:8] == 0;

always @(posedge clk) begin
    if (rst) begin
        state <= IDLE;
        dot   <= 0;
    end else begin
        case (state)
            IDLE: if (draw) begin
                state <= PRIME;
                dot   <= 5'd24;
            end
            PRIME: begin
                state <= MAP_SETTLE;
                dot   <= 0;
            end
            MAP_SETTLE: state <= MAP_CODE;
            MAP_CODE:   state <= MAP_ATTR;
            MAP_ATTR: begin
                tile  <= vram_data;
                state <= ROW;
            end
            ROW: if (advance) begin
                dot   <= 5'd8;
                state <= MAP_SETTLE;
                if (dot != 0) begin
                    dot   <= 5'd9;
                    state <= SHIFT;
                end
            end
            SHIFT: if (advance) begin
                dot <= dot + 5'd1;
                if (dot == 5'd24) state <= IDLE;
            end
            default: state <= IDLE;
        endcase
    end
end

jtframe_scroll #(
    .SIZE       ( 8  ),
    .VA         ( 10 ),
    .CW         ( 13 ),
    .MAP_HW     ( 8  ),
    .MAP_VW     ( 8  ),
    .COL_SCROLL ( 1  )
) u_scroll(
    .rst       ( rst                          ),
    .clk       ( clk                          ),
    .pxl_cen   ( advance                      ),
    .hs        ( 1'b0                         ),
    .vdump     ( {1'b0, raster_y}             ),
    .hdump     ( {4'd0, dot}                  ),
    .blankn    ( state == ROW                 ),
    .flip      ( 1'b0                         ),
    .scrx      ( {column, 4'd0}               ),
    .scry      ( yscroll                      ),
    .vram_addr ( map_addr                     ),
    .code      ( {bank, vram_data[1:0], tile} ),
    .pal       ( vram_data[5:2]               ),
    .hflip     ( vram_data[6]                 ),
    .vflip     ( vram_data[7]                 ),
    .rom_addr  ( rom_addr                     ),
    .rom_data  ( planes                       ),
    .rom_cs    ( rom_cs                       ),
    .rom_ok    ( rom_ok                       ),
    .pxl       ( buf_data                     )
);

endmodule
