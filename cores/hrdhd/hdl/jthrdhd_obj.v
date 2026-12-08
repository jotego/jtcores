/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_obj(
    input             rst, clk, start, flip,
    input      [ 8:0] render_line,
    output reg        draw_bank,
    output     [12:0] vram_addr,
    input      [ 7:0] vram_data,
    output reg [16:1] gfx_addr,
    output            gfx_cs,
    input             gfx_lo_ok, gfx_hi_ok,
    input      [15:0] gfx_lo_data, gfx_hi_data,
    output     [ 7:0] line_addr, line_data,
    output            line_we
);

localparam [3:0] IDLE=0, CLEAR=1, DESC=2, DECODE=3, TILE_LO=4,
                 TILE_HI=5, ATTR=6, FETCH=7, PIXELS=8, NEXT=9;
reg [3:0] state;
reg [8:0] queued_line;
reg       pending, draw_flip;
reg [7:0] raster_y, clear_x;
reg [2:0] desc_byte;
reg [7:0] desc_y, desc_code, desc_x, desc_bank;
reg [10:0] main_index, text_index;
reg [4:0] text_count;
reg       in_text, masked, text_mask, text_last;
reg [7:0] text_y;
reg signed [12:0] object_x, chain_x;
reg [1:0] tile_page;
reg [4:0] tile_x, tile_y;
reg [2:0] row, pixel;
reg       second_tile, tile_flip;
reg [7:0] tile_code;
reg [3:0] tile_pal;
reg [15:0] low_planes, high_planes;

wire [10:0] desc_index = in_text ? text_index : main_index;
wire [11:0] tile_index = {tile_page, tile_x, tile_y};
wire long_object = desc_code[7];
wire chained = long_object && desc_code[6];
wire signed [12:0] signed_x = $signed({{5{desc_bank[6]}}, desc_x});
wire signed [12:0] sprite_x = chained ? chain_x + 13'sd16 : signed_x;
wire signed [12:0] visible_left = draw_flip ? 13'sd128 : 13'sd0;
wire signed [12:0] visible_right = visible_left + 13'sd255;
wire sprite_visible = sprite_x <= visible_right && sprite_x >= visible_left - 13'sd15;
wire text_visible = signed_x <= visible_right && signed_x >= visible_left - 13'sd15;
wire [7:0] object_top = 8'd0 - desc_y - (long_object ? 8'd0 : 8'd16);
wire [7:0] object_row = raster_y - object_top;
wire [7:0] text_top = 8'hf0 - text_y;
wire [7:0] text_row = raster_y - text_top;
wire [7:0] text_call_top = 8'hf0 - desc_y;
wire [7:0] text_call_row = raster_y - text_call_top;
wire [8:0] next_line = start ? render_line : queued_line;
wire [8:0] unflipped_line = flip ? 9'd263 - next_line : next_line;
wire ready = gfx_lo_ok && gfx_hi_ok;
wire signed [12:0] source_x = object_x + $signed({9'd0, second_tile, pixel});
wire signed [12:0] screen_x = draw_flip ? 13'sd383 - source_x : source_x;
wire [2:0] bit_x = pixel ^ {3{tile_flip}};
wire [3:0] plane_bit = {bit_x[2], 1'b0, bit_x[1:0]};
wire [3:0] pen = {high_planes[plane_bit + 4'd4], high_planes[plane_bit],
                  low_planes[plane_bit + 4'd4], low_planes[plane_bit]};

assign vram_addr = state == DESC ? {desc_index, desc_byte[1:0]} :
                                   {tile_index, state == TILE_HI};
assign gfx_cs    = state == FETCH;
assign line_addr = state == CLEAR ? clear_x : screen_x[7:0];
assign line_data = state == CLEAR ? 8'hff : {tile_pal, pen};
assign line_we   = state == CLEAR || (state == PIXELS && screen_x[12:8] == 0 && pen != 4'hf);

always @(posedge clk) begin
    if (rst) begin
        state       <= IDLE;
        pending     <= 0;
        draw_bank   <= 0;
    end else if ((start || pending) && (state != FETCH || ready)) begin
        pending    <= 0;
        state      <= next_line >= 9'd16 && next_line < 9'd240 ? CLEAR : IDLE;
        draw_bank  <= next_line[0];
        draw_flip  <= flip;
        raster_y   <= unflipped_line[7:0];
        clear_x    <= 0;
        desc_byte  <= 0;
        main_index <= 11'h740;
        chain_x    <= 0;
        masked     <= 0;
        in_text    <= 0;
    end else begin
        if (start) begin
            queued_line <= render_line;
            pending     <= 1;
        end
        case (state)
            CLEAR: begin
                clear_x <= clear_x + 8'd1;
                if (&clear_x) state <= DESC;
            end
            DESC: begin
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
                if (in_text) begin
                    text_last <= desc_code[7] && !desc_bank[7];
                    object_x  <= signed_x;
                    tile_page <= desc_code[5:4];
                    tile_y    <= desc_y[7:3] - text_y[7:3] - 5'd2 + text_row[7:3];
                    row       <= text_row[2:0];
                    state     <= desc_code[7] && text_visible ? TILE_LO : NEXT;
                end else if (desc_bank[7:6] == 2'b11) begin
                    state <= NEXT;
                    if (text_call_row < 8'd16) begin
                        text_y     <= desc_y;
                        text_index <= main_index[3] ? 11'h670 : 11'h660;
                        text_count <= 0;
                        text_mask  <= !main_index[3] && raster_y >= text_call_top;
                        desc_byte  <= 0;
                        in_text    <= 1;
                        state      <= DESC;
                    end
                end else begin
                    chain_x   <= sprite_x;
                    object_x  <= sprite_x;
                    tile_page <= long_object ? desc_code[5:4] : {1'b0, desc_code[4]};
                    tile_y    <= (long_object ? 5'd0 : {desc_code[6:5], 3'b110}) + object_row[7:3];
                    row       <= object_row[2:0];
                    state     <= !masked && sprite_visible && (long_object || object_row < 8'd16) ? TILE_LO : NEXT;
                end
            end
            TILE_LO: state <= TILE_HI;
            TILE_HI: begin
                tile_code <= vram_data;
                state     <= ATTR;
            end
            ATTR: begin
                gfx_addr  <= {desc_bank[2:0], vram_data[1:0], tile_code, row ^ {3{vram_data[7]}}};
                tile_pal  <= vram_data[5:2];
                tile_flip <= vram_data[6];
                state     <= FETCH;
            end
            FETCH: if (ready) begin
                low_planes  <= ~gfx_lo_data;
                high_planes <= ~gfx_hi_data;
                pixel       <= 0;
                state       <= PIXELS;
            end
            PIXELS: begin
                pixel <= pixel + 3'd1;
                if (&pixel) begin
                    state <= NEXT;
                    if (!second_tile) begin
                        tile_x      <= tile_x + 5'd1;
                        second_tile <= 1;
                        state       <= TILE_LO;
                    end
                end
            end
            NEXT: begin
                desc_byte <= 0;
                state     <= DESC;
                if (in_text && !text_last && text_count != 5'd31) begin
                    text_index <= text_index + 11'd1;
                    text_count <= text_count + 5'd1;
                end else begin
                    if (in_text) masked <= masked | text_mask;
                    in_text    <= 0;
                    main_index <= main_index + 11'd1;
                    if (&main_index) state <= IDLE;
                end
            end
            default: ;
        endcase
    end
end

endmodule
