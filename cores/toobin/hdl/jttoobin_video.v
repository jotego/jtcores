/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_video(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 9:0] h,
    input      [ 8:0] v,
    input      [ 9:0] hscroll,
    input      [ 8:0] vscroll,
    input             vscroll_hold,
    input      [ 4:0] intensity,

    output reg [14:1] pfrd_addr,
    input      [15:0] pfrd_dout,
    output reg [17:1] pf_rom_addr,
    output            pf_rom_cs,
    input      [15:0] tile_a_data,
    input      [15:0] tile_b_data,
    input             tile_a_ok,
    input             tile_b_ok,

    output reg [12:1] anmord_addr,
    input      [15:0] anmord_dout,
    output reg [13:1] char_addr,
    output            char_cs,
    input      [15:0] char_data,
    input             char_ok,

    output     [10:1] palrd_addr,
    input      [15:0] palrd_dout,
    output reg [ 4:0] red,
    output reg [ 4:0] green,
    output reg [ 4:0] blue
);

localparam IDLE = 3'd0, RAM_WAIT = 3'd1, ATTR = 3'd2, CODE = 3'd3, ROM = 3'd4;

reg  [ 8:0] pf_y;
wire [ 9:0] render_h = h == 10'd639 ? 10'd0 : h + 10'd1;
wire [ 8:0] render_v = h == 10'd639 ? (v == 9'd415 ? 9'd0 : v + 9'd1) : v;
wire        visible  = render_h < 10'd512 && render_v < 9'd384;
wire [ 9:0] pf_x     = render_h + hscroll;
wire        next_row = h >= 10'd624;
wire [ 9:0] look_h   = next_row ? h - 10'd624 : h + 10'd16;
wire [ 8:0] look_v   = next_row ? (v == 9'd415 ? 9'd0 : v + 9'd1) : v;
wire [ 9:0] look_pf  = look_h + hscroll;
wire        prefetch = pxl_cen && h[2:0] == 3'd0 && look_v < 9'd384;

reg  [ 2:0] pf_state, an_state;
reg  [12:0] pf_tag, pf_row_tag [0:3];
reg  [14:0] an_tag, an_row_tag [0:3];
reg  [ 3:0] pf_valid, an_valid;
reg  [ 5:0] pf_attr;
reg  [ 3:0] an_color;
reg         pf_flip, an_flip;
reg  [38:0] pf_rows [0:3];
reg  [20:0] an_rows [0:3];
reg  [ 2:0] pf_rom_y, an_rom_y;

wire [ 1:0] pf_index = pf_x[4:3];
wire [ 1:0] an_index = render_h[4:3];
wire [38:0] pf_row   = pf_rows[pf_index];
wire [20:0] an_row   = an_rows[an_index];
wire [ 2:0] pf_col   = pf_x[2:0] ^ {3{pf_row[38]}};
wire [ 2:0] an_col   = render_h[2:0] ^ {3{an_row[20]}};
wire [15:0] pf_group = pf_col[2] ? pf_row[31:16] : pf_row[15:0];
wire [ 7:0] an_group = an_col[2] ? an_row[15:8] : an_row[7:0];
wire [ 1:0] pf_bit   = ~pf_col[1:0];
wire [ 1:0] an_bit   = ~an_col[1:0];
wire [ 3:0] pf_pixel = {pf_group[{2'd3,pf_bit}], pf_group[{2'd2,pf_bit}],
                        pf_group[{2'd1,pf_bit}], pf_group[{2'd0,pf_bit}]};
wire [ 1:0] an_pixel = {an_group[{1'b1,an_bit}], an_group[{1'b0,an_bit}]};
wire pf_match = pf_valid[pf_index] && pf_row_tag[pf_index] == {pf_y[8:3],pf_x[9:3]};
wire an_match = an_valid[an_index] && an_row_tag[an_index] == {render_v,render_h[8:3]};
wire [1:0] palette_source;

assign pf_rom_cs = pf_state == ROM;
assign char_cs   = an_state == ROM;
assign palrd_addr = palette_source == 2'b10 ? {4'b1000, an_row[19:16], an_pixel} :
                    palette_source == 2'b00 && pf_match ? {2'b00, pf_row[35:32], pf_pixel} : 10'd0;

jttoobin_priority u_priority(
    .cram_n         ( 1'b1                       ),
    .mo_priority    ( 2'b00                      ),
    .mo_transparent ( 1'b1                       ),
    .mo_pixel3      ( 1'b0                       ),
    .alpha_pixel    ( an_match ? an_pixel : 2'b00 ),
    .pf_pixel3      ( pf_pixel[3]                ),
    .pf_priority    ( pf_row[37:36]             ),
    .source_sel     ( palette_source            )
);

function [4:0] channel;
    input [4:0] color;
    input [4:0] z;
    input       bypass;
    reg  [ 5:0] gain;
    reg  [10:0] scaled;
    begin
        gain = 6'd32 - {1'b0,z};
        scaled = color * gain;
        channel = bypass ? color : scaled[9:5];
    end
endfunction

always @(posedge clk) begin
    if (rst) begin
        pf_y        <= 0;
        pf_state    <= IDLE;
        an_state    <= IDLE;
        pf_valid    <= 0;
        an_valid    <= 0;
        pfrd_addr   <= 0;
        anmord_addr <= 0;
        pf_rom_addr <= 0;
        char_addr   <= 0;
        {red,green,blue} <= 0;
    end else begin
        if (pxl_cen && h == 10'd607)
            pf_y <= v == 9'd415 || !vscroll_hold ? vscroll : pf_y + 9'd1;

        case (pf_state)
            IDLE: if (prefetch && look_h < 10'd520) begin
                pfrd_addr <= {pf_y[8:3], look_pf[9:3], 1'b0};
                pf_tag    <= {pf_y[8:3], look_pf[9:3]};
                pf_rom_y  <= pf_y[2:0];
                pf_state  <= RAM_WAIT;
            end
            RAM_WAIT: begin
                pfrd_addr[1] <= 1;
                pf_state     <= ATTR;
            end
            ATTR: begin
                pf_attr  <= pfrd_dout[5:0];
                pf_state <= CODE;
            end
            CODE: begin
                pf_flip     <= pfrd_dout[14];
                pf_rom_addr <= {pfrd_dout[13:0], pf_rom_y ^ {3{pfrd_dout[15]}}};
                pf_state    <= ROM;
            end
            ROM: if (tile_a_ok && tile_b_ok) begin
                pf_rows[pf_tag[1:0]] <= {pf_flip, pf_attr,
                    tile_b_data[15:8], tile_a_data[15:8], tile_b_data[7:0], tile_a_data[7:0]};
                pf_row_tag[pf_tag[1:0]] <= pf_tag;
                pf_valid[pf_tag[1:0]]   <= 1;
                pf_state <= IDLE;
            end
            default: pf_state <= IDLE;
        endcase

        case (an_state)
            IDLE: if (prefetch && !look_h[9]) begin
                anmord_addr <= {look_v[8:3], look_h[8:3]};
                an_tag      <= {look_v, look_h[8:3]};
                an_rom_y    <= look_v[2:0];
                an_state    <= RAM_WAIT;
            end
            RAM_WAIT: an_state <= CODE;
            CODE: begin
                an_color  <= anmord_dout[15:12];
                an_flip   <= anmord_dout[11];
                char_addr <= {anmord_dout[9:0], an_rom_y};
                an_state  <= ROM;
            end
            ROM: if (char_ok) begin
                an_rows[an_tag[1:0]]    <= {an_flip, an_color, char_data};
                an_row_tag[an_tag[1:0]] <= an_tag;
                an_valid[an_tag[1:0]]   <= 1;
                an_state <= IDLE;
            end
            default: an_state <= IDLE;
        endcase

        if (pxl_cen) begin
            red   <= visible ? channel(palrd_dout[14:10], intensity, palrd_dout[15]) : 5'd0;
            green <= visible ? channel(palrd_dout[ 9: 5], intensity, palrd_dout[15]) : 5'd0;
            blue  <= visible ? channel(palrd_dout[ 4: 0], intensity, palrd_dout[15]) : 5'd0;
        end
    end
end

endmodule
