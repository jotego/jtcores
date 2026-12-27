/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_layers(
    input             rst, clk, pxl_cen,
    input      [ 8:0] h, v,
    input      [ 7:0] ly,
    input             flip,
    input             wr,
    input      [12:0] addr,
    input      [ 7:0] din,
    output     [ 7:0] ram_dout,
    output     [13:0] text_addr,
    output     [14:0] tile_addr,
    input      [ 7:0] text_data, tile_data,
    output     [ 7:0] text_px, tile_px,
    output            tile_valid
);

wire [10:0] tx_addr, bg_addr;
wire [ 7:0] tx_data, bg_data, tx_cpu, bg_cpu;
wire [ 2:0] phase = h[2:0];
reg  [ 8:0] sx, sy, xp;
reg  [ 7:0] data_l;
reg  [ 4:0] sel_l;
wire [ 4:0] sel = wr && addr[12:8] == 5'h03 && addr[4:3] == 1 ? 5'b1 << addr[2:0] : 5'd0;
wire [ 4:0] load = sel_l & ~sel;
wire        hx7 = (h[8] ? h[7] : h[6]) ^ flip;
wire [ 8:0] hx = {~h[8], hx7, h[6:0] ^ {7{flip}}};
wire [ 8:0] yp = sy + {1'b0, ly ^ {8{flip}}};
wire [ 2:0] timing = xp[2:0] ^ {3{flip}};

assign ram_dout = addr[11] ? bg_cpu : tx_cpu;
assign bg_addr  = {xp[8:4],yp[8:4],timing[1]};

always @(posedge clk) begin
    if (rst) begin
        sx     <= 0;
        sy     <= 0;
        xp     <= 0;
        sel_l  <= 0;
        data_l <= 0;
    end else begin
        if (pxl_cen) xp <= hx + sx;
        sel_l <= sel;
        if (wr) data_l <= din;
        if (load[0]) sx[7:0] <= data_l;
        if (load[1]) sx[8]   <= data_l[0];
        if (load[2]) sy[7:0] <= data_l;
        if (load[3]) sy[8]   <= data_l[0];
    end
end

jtargus_txram u_txram(
    .hcol     ( h[7:3]  ),
    .vrow     ( v[5:3]  ),
    .h1       ( h[1]    ),
    .v7       ( v[7]    ),
    .ly6      ( ly[6]   ),
    .invert   ( flip    ),
    .cpu_sel  ( 1'b0    ),
    .wr_n     ( 1'b1    ),
    .inhibit  ( 1'b0    ),
    .ba       ( 11'd0   ),
    .ram_addr ( tx_addr ),
    .we_n     (         )
);

jtframe_dual_ram #(.AW(11)) u_char_ram(
    .clk0  ( clk                      ),
    .addr0 ( addr[10:0]               ),
    .data0 ( din                      ),
    .we0   ( wr && addr[12:11] == 2   ),
    .q0    ( tx_cpu                   ),
    .clk1  ( clk                      ),
    .addr1 ( tx_addr                  ),
    .data1 ( 8'd0                     ),
    .we1   ( 1'b0                     ),
    .q1    ( tx_data                  )
);

jtargus_text u_text(
    .rst       ( rst                                  ),
    .clk       ( clk                                  ),
    .pxl_cen   ( pxl_cen                              ),
    .code_cen  ( pxl_cen && (phase==5 || phase==7)    ),
    .attr_cen  ( pxl_cen && phase==7                  ),
    .row_cen   ( pxl_cen && h[4:0]==15                ),
    .color_cen ( pxl_cen && phase==1                  ),
    .byte_cen  ( pxl_cen && h[0]                      ),
    .ram_data  ( tx_data                              ),
    .scan_y    ( v[2:0]                               ),
    .ds5       ( flip                                 ),
    .h2        ( h[2]                                 ),
    .h1        ( h[1]                                 ),
    .h0        ( h[0]                                 ),
    .rom_addr  ( text_addr                            ),
    .rom_data  ( text_data                            ),
    .pal_addr  ( text_px                              )
);

jtframe_dual_ram #(.AW(11)) u_tile_ram(
    .clk0  ( clk                      ),
    .addr0 ( addr[10:0]               ),
    .data0 ( din                      ),
    .we0   ( wr && addr[12:11] == 3   ),
    .q0    ( bg_cpu                   ),
    .clk1  ( clk                      ),
    .addr1 ( bg_addr                  ),
    .data1 ( 8'd0                     ),
    .we1   ( 1'b0                     ),
    .q1    ( bg_data                  )
);

jtargus_bg1 u_bg1(
    .rst         ( rst                                     ),
    .clk         ( clk                                     ),
    .ram_cen     ( pxl_cen && (timing==5 || timing==7)      ),
    .load_cen    ( pxl_cen && timing==7                     ),
    .color_cen   ( pxl_cen && timing==1                     ),
    .byte_cen    ( pxl_cen && timing[0]                     ),
    .enable_cen  ( load[4]                                  ),
    .enable_data ( data_l[0]                                ),
    .ram_data    ( bg_data                                  ),
    .scan_x      ( xp[3:0]                                  ),
    .scan_y      ( yp[3:0]                                  ),
    .rom_addr    ( tile_addr                                ),
    .rom_data    ( tile_data                                ),
    .tile_addr   ( tile_px                                  ),
    .tile_valid  ( tile_valid                               )
);

endmodule
