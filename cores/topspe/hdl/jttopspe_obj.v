/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_obj(
    input                   rst, clk, pxl_cen, line_cen,
    input      [ 8:0]       hdump, draw_line,
    output     [11:2]       desc_addr,
    input      [31:0]       desc_data,
    output     [15:2]       map_addr,
    input      [31:0]       map_data,
    output reg [20:3]       rom_addr,
    output                  rom_cs,
    input      [63:0]       rom_data,
    input                   rom_ok,
    output     [12:0]       pixel
);

localparam [3:0] IDLE=0, DESC_ADDR=1, DESC_LOW=2, DESC_HIGH=3, CHECK=4,
                 FIND_ROW=5, MAP_ADDR=6, MAP_DATA=7, MAP_TILE=8,
                 FETCH=9, DRAW=10, ADVANCE=11, DRAIN=12;

reg [ 3:0] state;
reg [ 8:0] index;
reg [ 8:0] render_y;
reg [31:0] desc_lo, map_pair;
reg [ 7:0] map_page, color, zoom_x, zoom_y;
reg        priority_low, flip_x, flip_y, write_phase;
reg signed [10:0] x_origin, line_in_obj;
reg [11:0] y_edge;
reg [10:0] x_edge;
reg [ 3:0] tile_y;
reg [ 2:0] tile_x, pixel_y;
reg [ 4:0] pixels_left;
reg signed [10:0] dest_x;
reg [14:0] phase_x, step_x;
reg [63:0] pixels;
reg [ 1:0] pixel_delay;

wire signed [10:0] raw_x = $signed({2'd0, desc_data[8:0]});
wire signed [10:0] raw_y = $signed({2'd0, desc_lo[8:0]}) + 11'sd130 -
                           $signed({4'd0, desc_lo[15:9]});
wire [11:0] y_next = y_edge + {4'd0, zoom_y};
wire [10:0] x_next = x_edge + {3'd0, zoom_x};
wire [ 3:0] tile_height = y_next[7:4] - y_edge[7:4];
wire [ 4:0] tile_width  = x_next[7:3] - x_edge[7:3];
wire [ 2:0] y_in_tile = line_in_obj[2:0] - y_edge[6:4];
wire [ 3:0] y_sample = flip_y ? tile_height - 4'd1 - {1'b0, y_in_tile} : {1'b0, y_in_tile};
wire [14:0] y_step = scale_step({1'b0, tile_height}) >> 1;
wire [14:0] y_phase = y_sample * y_step;
wire signed [10:0] tile_left = x_origin + $signed({3'd0, x_edge[10:3]});
wire signed [10:0] tile_right = x_origin + $signed({3'd0, x_next[10:3]});
wire [ 2:0] map_x = tile_x ^ {3{flip_x}};
wire [15:0] tile = map_x[0] ? map_pair[31:16] : map_pair[15:0];
wire [ 3:0] source_x = phase_x[13:10];
wire [ 5:0] bit_x = {2'd0, source_x[3], ~source_x[2:0]};
wire [ 3:0] pen = {pixels[bit_x], pixels[bit_x+6'd16], pixels[bit_x+6'd32], pixels[bit_x+6'd48]};

assign desc_addr = {index, state == DESC_LOW};
assign map_addr  = {map_page, tile_y ^ {4{flip_y}}, map_x[2:1]};
assign rom_cs = state == FETCH || state == DRAIN;

function [14:0] scale_step(input [4:0] width);
    case (width)
        5'd1:  scale_step = 15'd16384;
        5'd2:  scale_step = 15'd8192;
        5'd3:  scale_step = 15'd5461;
        5'd4:  scale_step = 15'd4096;
        5'd5:  scale_step = 15'd3276;
        5'd6:  scale_step = 15'd2730;
        5'd7:  scale_step = 15'd2340;
        5'd8:  scale_step = 15'd2048;
        5'd9:  scale_step = 15'd1820;
        5'd10: scale_step = 15'd1638;
        5'd11: scale_step = 15'd1489;
        5'd12: scale_step = 15'd1365;
        5'd13: scale_step = 15'd1260;
        5'd14: scale_step = 15'd1170;
        5'd15: scale_step = 15'd1092;
        5'd16: scale_step = 15'd1024;
        default: scale_step = 0;
    endcase
endfunction

always @(posedge clk) begin
    pixel_delay <= {pixel_delay[0], pxl_cen};
    if (rst) begin
        state       <= IDLE;
        index       <= 0;
        rom_addr    <= 0;
        pixel_delay <= 0;
    end else if (line_cen) begin
        index    <= 0;
        render_y <= draw_line;
        if (rom_cs && !rom_ok) state <= DRAIN;
        else state <= draw_line >= 9'd16 && draw_line <= 9'd255 ? DESC_ADDR : IDLE;
    end else begin
        case (state)
            DESC_ADDR: state <= DESC_LOW;
            DESC_LOW: begin
                desc_lo <= desc_data;
                state   <= DESC_HIGH;
            end
            DESC_HIGH: begin
                x_origin    <= raw_x > 11'sd320 ? raw_x - 11'sd512 : raw_x;
                line_in_obj <= $signed({2'd0, render_y}) - raw_y +
                               (raw_y > 11'sd320 ? 11'sd512 : 11'sd0);
                zoom_x      <= {1'b0, desc_lo[22:16]} + 8'd1;
                zoom_y      <= {1'b0, desc_lo[15:9]} + 8'd1;
                flip_y      <= desc_lo[31];
                flip_x      <= desc_data[14];
                priority_low <= desc_data[15];
                color       <= desc_data[31:24];
                map_page    <= desc_data[23:16];
                y_edge      <= 0;
                x_edge      <= 0;
                tile_y      <= 0;
                tile_x      <= 0;
                state       <= desc_lo[8:0] == 9'h180 ? IDLE : CHECK;
            end
            CHECK: begin
                if (line_in_obj >= 0 && line_in_obj < $signed({3'd0, zoom_y}) &&
                    x_origin < 11'sd320 && x_origin + $signed({3'd0, zoom_x}) > 0) begin
                    state <= FIND_ROW;
                end else begin
                    index <= index + 9'd1;
                    state <= &index ? IDLE : DESC_ADDR;
                end
            end
            FIND_ROW: begin
                if (line_in_obj < $signed({3'd0, y_next[11:4]})) begin
                    pixel_y <= y_phase[12:10];
                    state   <= MAP_ADDR;
                end else begin
                    y_edge <= y_next;
                    tile_y <= tile_y + 4'd1;
                end
            end
            MAP_ADDR: state <= MAP_DATA;
            MAP_DATA: begin
                map_pair <= map_data;
                state    <= MAP_TILE;
            end
            MAP_TILE: begin
                if (tile[15] || tile_width == 0 || tile_left >= 11'sd320 || tile_right <= 0) begin
                    state <= ADVANCE;
                end else begin
                    rom_addr    <= {tile[14:0], pixel_y};
                    dest_x      <= tile_left;
                    pixels_left <= tile_width;
                    step_x      <= scale_step(tile_width);
                    phase_x     <= flip_x ? ({10'd0, tile_width} - 15'd1) * scale_step(tile_width) : 15'd0;
                    state       <= FETCH;
                end
            end
            FETCH: if (rom_ok) begin
                pixels      <= rom_data;
                write_phase <= 0;
                state       <= DRAW;
            end
            DRAW: begin
                write_phase <= !write_phase;
                if (write_phase) begin
                    if (pixels_left == 5'd1) state <= ADVANCE;
                    pixels_left <= pixels_left - 5'd1;
                    dest_x      <= dest_x + 11'sd1;
                    phase_x     <= flip_x ? phase_x - step_x : phase_x + step_x;
                end
            end
            ADVANCE: begin
                x_edge <= x_next;
                tile_x <= tile_x + 3'd1;
                if (&tile_x) begin
                    index <= index + 9'd1;
                    state <= &index ? IDLE : DESC_ADDR;
                end else begin
                    state <= tile_x[0] ? MAP_ADDR : MAP_TILE;
                end
            end
            DRAIN: if (rom_ok) state <= render_y >= 9'd16 && render_y <= 9'd255 ? DESC_ADDR : IDLE;
            default: state <= IDLE;
        endcase
    end
end

jtframe_obj_buffer #(
    .DW       ( 13 ),
    .ALPHA    ( 0  ),
    .KEEP_OLD ( 1  )
) u_line(
    .clk     ( clk                                               ),
    .LHBL    ( !line_cen                                         ),
    .flip    ( 1'b0                                              ),
    .wr_data ( {priority_low, color, pen}                        ),
    .wr_addr ( dest_x[8:0]                                       ),
    .we      ( state == DRAW && dest_x >= 0 && dest_x < 11'sd320 ),
    .rd_addr ( hdump                                             ),
    .rd      ( pixel_delay[1] && hdump < 9'd320                  ),
    .rd_data ( pixel                                             )
);

endmodule
