/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_palette(
    input             rst, clk, pxl_cen,
    input             wr,
    input      [12:0] addr,
    input      [ 7:0] din,
    output     [ 7:0] dout,
    input      [ 7:0] map_px, tile_px, text_px, vl,
    input             tile_valid, blank,
    output reg [11:0] dac,
    output reg        valid
);

wire [ 9:0] pal_addr;
wire [ 7:0] bg_low, bg_high;
reg  [ 7:0] obj_low, obj_high;
wire [ 7:0] obj_q[0:1];
reg         capture;
wire [ 7:0] bg_cpu[0:1], obj_cpu[0:1];
wire [11:0] mixed;
wire        pal_valid;
reg         behind, opaque;

wire obj_en = !pal_addr[9] && !(pal_addr[8] && behind);
wire bg_en  = !(obj_en && opaque) || obj_high[3];

assign dout = addr[11] ? (addr[10] ? {bg_cpu[1][7:4],4'hf} : bg_cpu[0]) :
              addr[12:8]==5'h04 ? obj_cpu[addr[7]] : 8'hff;

jtargus_priority u_priority(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .map_addr   ( map_px     ),
    .tile_addr  ( tile_px    ),
    .text_addr  ( text_px    ),
    .tile_valid ( tile_valid ),
    .cpu_cs     ( 1'b0       ),
    .cpu_addr   ( 10'd0      ),
    .pal_valid  ( pal_valid  ),
    .pal_addr   ( pal_addr   )
);

generate
    genvar i;
    for (i=0; i<2; i=i+1) begin : bank
        wire [7:0] bg;
        jtframe_dual_ram #(.AW(10)) u_bg(
            .clk0  ( clk                                    ),
            .addr0 ( addr[9:0]                              ),
            .data0 ( din                                    ),
            .we0   ( wr && addr[12:11]==1 && addr[10]==i    ),
            .q0    ( bg_cpu[i]                              ),
            .clk1  ( clk                                    ),
            .addr1 ( pal_addr                               ),
            .data1 ( 8'd0                                   ),
            .we1   ( 1'b0                                   ),
            .q1    ( bg                                     )
        );

        jtframe_dual_ram_cen #(.AW(7)) u_obj(
            .cen0  ( 1'b1                                   ),
            .cen1  ( pxl_cen                                ),
            .clk0  ( clk                                    ),
            .addr0 ( addr[6:0]                              ),
            .data0 ( din                                    ),
            .we0   ( wr && addr[12:8]==5'h04 && addr[7]==i  ),
            .q0    ( obj_cpu[i]                             ),
            .clk1  ( clk                                    ),
            .addr1 ( vl[6:0]                                ),
            .data1 ( 8'd0                                   ),
            .we1   ( 1'b0                                   ),
            .q1    ( obj_q[i]                               )
        );
        if (i==0) assign bg_low  = bg;
        else      assign bg_high = bg;
    end
endgenerate

jtargus_adder u_mix(
    .background ( {bg_low, bg_high[7:4]}   ),
    .magnitude  ( {obj_low,obj_high[7:4]}  ),
    .subtract   ( obj_high[2:0]            ),
    .bg_en      ( bg_en                    ),
    .obj_en     ( obj_en                   ),
    .px         ( mixed                    )
);

always @(posedge clk) begin
    capture <= !rst && pxl_cen;
    if (capture) begin
        obj_low  <= obj_q[0];
        obj_high <= obj_q[1];
    end
end

always @(posedge clk) begin
    if (rst) begin
        behind <= 0;
        opaque <= 0;
        dac    <= 0;
        valid  <= 0;
    end else if (pxl_cen) begin
        behind <= vl[7];
        opaque <= vl[3:0] != 15;
        dac    <= blank ? 12'd0 : mixed;
        valid  <= !blank && pal_valid;
    end
end

endmodule
