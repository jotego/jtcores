/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_obj(
    input             rst, clk, start, flip,
    input      [ 8:0] render_line,
    output reg        draw_bank,
    output reg [12:0] vram_addr,
    input      [ 7:0] vram_data,
    output     [16:1] gfx_addr,
    output            gfx_cs,
    input             gfx_lo_ok, gfx_hi_ok,
    input      [15:0] gfx_lo_data, gfx_hi_data,
    output     [ 7:0] line_addr, line_data,
    output            line_we
);

localparam [3:0] IDLE=0, CLEAR=1, SCAN=2, DECODE=3, TEXT_READ=4,
                 TILE_CODE=5, TILE_ATTR=6, TILE_LATCH=7, DRAW_START=8,
                 DRAW_WAIT=9, COLUMN_START=10, COLUMN_WAIT=11, NEXT=12;
reg [3:0] state;
reg [8:0] queued_line;
reg       pending, draw_flip;
reg [7:0] clear_x;
reg [2:0] desc_byte;
reg [7:0] desc_y, desc_code, desc_x, desc_bank;
reg [10:0] text_index;
reg [4:0] text_count;
reg       in_text, masked, text_mask, text_last, text_list;
reg [7:0] text_y;
reg signed [12:0] object_x, chain_x;
reg [1:0] tile_page;
reg [4:0] tile_x, tile_y;
reg [2:0] row;
reg       second_tile;
reg [7:0] tile_code, tile_attr;

wire [9:0] scan_addr;
wire [1:0] scan_step;
wire [8:0] scan_y;
wire scan_cen, scan_draw;
wire scan_end  = &scan_addr[9:8];
wire scan_busy = state != SCAN || scan_end || start || pending;
wire [7:0] raster_y = scan_y[7:0];
wire [11:0] tile_index = {tile_page, tile_x, tile_y};
wire long_object = desc_code[7];
wire chained = long_object && desc_code[6];
wire signed [12:0] signed_x = $signed({{5{desc_bank[6]}}, desc_x});
wire signed [12:0] scan_x = chained ? chain_x + 13'sd16 : $signed({{5{vram_data[6]}}, desc_x});
wire signed [12:0] visible_left = draw_flip ? 13'sd128 : 13'sd0;
wire signed [12:0] visible_right = visible_left + 13'sd255;
wire scan_visible = scan_x <= visible_right && scan_x >= visible_left - 13'sd15;
wire text_visible = signed_x <= visible_right && signed_x >= visible_left - 13'sd15;
wire [7:0] object_row = raster_y + desc_y + 8'd16;
wire [7:0] text_top = 8'hf0 - text_y;
wire [7:0] text_row = raster_y - text_top;
wire [7:0] text_call_top = 8'hf0 - desc_y;
wire [7:0] text_call_row = raster_y - text_call_top;
wire scan_text = vram_data[7:6] == 2'b11;
wire inzone = scan_text ? text_call_row < 8'd16 :
                            !masked && scan_visible && (long_object || object_row < 8'd16);
wire [8:0] next_line = start ? render_line : queued_line;
wire [8:0] unflipped_line = flip ? 9'd263 - next_line : next_line;
reg  [8:0] scan_line;
wire new_line = (start || pending) && state != DRAW_WAIT && state != COLUMN_WAIT;
wire ready = gfx_lo_ok && gfx_hi_ok;
wire [31:0] planar = ~{gfx_hi_data[15:12], gfx_hi_data[7:4], gfx_hi_data[11:8], gfx_hi_data[3:0],
                       gfx_lo_data[15:12], gfx_lo_data[7:4], gfx_lo_data[11:8], gfx_lo_data[3:0]};
wire [19:2] sprite_rom_addr;
wire [16:1] column_rom_addr;
wire [12:0] column_vram_addr;
wire sprite_rom_cs, column_rom_cs, draw_busy, column_busy;
wire [ 8:0] sprite_addr;
wire [ 7:0] sprite_pixel, column_addr, column_pixel;
wire sprite_we, column_we;
wire is_column = state == COLUMN_START || state == COLUMN_WAIT;
wire [8:0] source_x = object_x[8:0] + {5'd0, second_tile, 3'd0};
wire [8:0] tile_screen_x = draw_flip ? 9'd376 - source_x : source_x;
wire [7:0] pixel = is_column ? column_pixel : sprite_pixel;
wire pixel_we = is_column ? column_we : sprite_we && !sprite_addr[8];

assign gfx_addr  = is_column ? column_rom_addr : {sprite_rom_addr[19:7], sprite_rom_addr[4:2]};
assign gfx_cs    = is_column ? column_rom_cs : sprite_rom_cs && draw_busy;
assign line_addr = state == CLEAR ? clear_x : is_column ? column_addr : sprite_addr[7:0];
assign line_data = state == CLEAR ? 8'hff : pixel;
assign line_we   = state == CLEAR || (pixel_we && pixel[3:0] != 4'hf);

always @* begin
    case (state)
        TEXT_READ:    vram_addr = {text_index, desc_byte[1:0]};
        TILE_CODE,
        TILE_ATTR:    vram_addr = {tile_index, state == TILE_ATTR};
        COLUMN_START,
        COLUMN_WAIT:  vram_addr = column_vram_addr;
        default:      vram_addr = 13'h1d00 + {3'd0, scan_addr};
    endcase
end

always @(posedge clk) begin
    if (rst) begin
        state     <= IDLE;
        pending   <= 0;
        draw_bank <= 0;
    end else if (new_line) begin
        pending   <= 0;
        state     <= next_line >= 9'd16 && next_line < 9'd240 ? CLEAR : IDLE;
        draw_bank <= next_line[0];
        draw_flip <= flip;
        scan_line <= unflipped_line;
        clear_x   <= 0;
        chain_x   <= 0;
        masked    <= 0;
        in_text   <= 0;
    end else begin
        if (start) begin
            queued_line <= render_line;
            pending     <= 1;
        end
        case (state)
            CLEAR: begin
                clear_x <= clear_x + 8'd1;
                if (&clear_x) state <= SCAN;
            end
            SCAN: begin
                if (scan_end && !scan_draw) state <= IDLE;
                if (scan_cen && !scan_busy) begin
                    case (scan_step)
                        2'd0: desc_y    <= vram_data;
                        2'd1: desc_code <= vram_data;
                        2'd2: desc_x    <= vram_data;
                        2'd3: begin
                            desc_bank <= vram_data;
                            text_list <= scan_addr[5];
                            if (!scan_text) begin
                                object_x <= scan_x;
                                chain_x  <= scan_x;
                            end
                        end
                    endcase
                end
                if (scan_draw && !scan_cen) state <= DECODE;
            end
            TEXT_READ: begin
                desc_byte <= desc_byte + 3'd1;
                case (desc_byte)
                    3'd1: desc_y    <= vram_data;
                    3'd2: desc_code <= vram_data;
                    3'd3: desc_x    <= vram_data;
                    3'd4: begin
                        desc_bank <= vram_data;
                        state     <= DECODE;
                    end
                    default: ;
                endcase
            end
            DECODE: begin
                second_tile <= 0;
                tile_x      <= {desc_code[3:0], 1'b0};
                state       <= NEXT;
                if (in_text) begin
                    text_last <= desc_code[7] && !desc_bank[7];
                    object_x  <= signed_x;
                    tile_page <= desc_code[5:4];
                    tile_y    <= desc_y[7:3] - text_y[7:3] - 5'd2 + text_row[7:3];
                    row       <= text_row[2:0];
                    if (desc_code[7] && text_visible) state <= TILE_CODE;
                end else if (desc_bank[7:6] == 2'b11) begin
                    text_y     <= desc_y;
                    text_index <= text_list ? 11'h670 : 11'h660;
                    text_count <= 0;
                    text_mask  <= !text_list && raster_y >= text_call_top;
                    desc_byte  <= 0;
                    in_text    <= 1;
                    state      <= TEXT_READ;
                end else begin
                    tile_page <= {1'b0, desc_code[4]};
                    tile_y    <= {desc_code[6:5], 3'b110} + object_row[7:3];
                    row       <= object_row[2:0];
                    state     <= long_object ? COLUMN_START : TILE_CODE;
                end
            end
            TILE_CODE: state <= TILE_ATTR;
            TILE_ATTR: begin
                tile_code <= vram_data;
                state     <= TILE_LATCH;
            end
            TILE_LATCH: begin
                tile_attr <= vram_data;
                state     <= DRAW_START;
            end
            DRAW_START: state <= DRAW_WAIT;
            DRAW_WAIT: if (!draw_busy) begin
                state <= NEXT;
                if (!second_tile) begin
                    tile_x      <= tile_x + 5'd1;
                    second_tile <= 1;
                    state       <= TILE_CODE;
                end
            end
            COLUMN_START: state <= COLUMN_WAIT;
            COLUMN_WAIT: if (!column_busy) state <= NEXT;
            NEXT: begin
                state <= SCAN;
                if (in_text && !text_last && text_count != 5'd31) begin
                    desc_byte  <= 0;
                    text_index <= text_index + 11'd1;
                    text_count <= text_count + 5'd1;
                    state      <= TEXT_READ;
                end else begin
                    if (in_text) masked <= masked | text_mask;
                    in_text <= 0;
                end
            end
            default: ;
        endcase
    end
end

jtframe_objscan #(
    .OBJW  ( 8 ),
    .STW   ( 2 ),
    .HREPW ( 1 )
) u_scan(
    .clk       ( clk                         ),
    .hs        ( state == CLEAR && clear_x<2 ),
    .blankn    ( !rst                        ),
    .vrender   ( scan_line                   ),
    .vlatch    ( scan_y                      ),
    .cen       ( scan_cen                    ),
    .draw_step ( scan_step == 2'd3           ),
    .skip      ( 1'b0                        ),
    .inzone    ( inzone                      ),
    .hsize     ( 1'b0                        ),
    .haddr     (                             ),
    .hsub      (                             ),
    .hcnt_nx   (                             ),
    .hflip     ( 1'b0                        ),
    .dr_busy   ( scan_busy                   ),
    .dr_draw   ( scan_draw                   ),
    .addr      ( scan_addr                   ),
    .step      ( scan_step                   )
);

jtframe_draw #(
    .AW ( 9  ),
    .CW ( 13 )
) u_draw(
    .rst      ( rst                                       ),
    .clk      ( clk                                       ),
    .draw     ( state == DRAW_START && !new_line          ),
    .busy     ( draw_busy                                 ),
    .code     ( {desc_bank[2:0],tile_attr[1:0],tile_code} ),
    .xpos     ( tile_screen_x                             ),
    .ysub     ( {1'b0,row}                                ),
    .trunc    ( 2'b10                                     ),
    .hzoom    ( 6'd0                                      ),
    .hz_keep  ( 1'b0                                      ),
    .hflip    ( tile_attr[6] ^ draw_flip                  ),
    .vflip    ( tile_attr[7]                              ),
    .pal      ( tile_attr[5:2]                            ),
    .rom_addr ( sprite_rom_addr                           ),
    .rom_cs   ( sprite_rom_cs                             ),
    .rom_ok   ( ready                                     ),
    .rom_data ( planar                                    ),
    .buf_addr ( sprite_addr                               ),
    .buf_we   ( sprite_we                                 ),
    .buf_din  ( sprite_pixel                              )
);

jthrdhd_scroll u_column(
    .rst       ( rst                                ),
    .clk       ( clk                                ),
    .draw      ( state == COLUMN_START && !new_line ),
    .flip      ( draw_flip                          ),
    .xpos      ( object_x                           ),
    .raster_y  ( raster_y                           ),
    .yscroll   ( desc_y                             ),
    .page      ( desc_code[5:4]                     ),
    .column    ( desc_code[3:0]                     ),
    .bank      ( desc_bank[2:0]                     ),
    .busy      ( column_busy                        ),
    .vram_addr ( column_vram_addr                   ),
    .vram_data ( vram_data                          ),
    .rom_addr  ( column_rom_addr                    ),
    .rom_cs    ( column_rom_cs                      ),
    .rom_ok    ( ready                              ),
    .rom_data  ( planar                             ),
    .buf_addr  ( column_addr                        ),
    .buf_data  ( column_pixel                       ),
    .buf_we    ( column_we                          )
);

endmodule
