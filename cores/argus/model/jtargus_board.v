/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_board(
    input                rst, clk, pxl_cen, cen, snd_cen,
    input                wait_n,
    input         [ 7:0] sys, joy1, joy2, dsw1, dsw2,
    output        [16:0] rom_addr,
    output               rom_cs,
    input         [ 7:0] rom_data,
    output        [13:0] snd_addr,
    output               snd_rom_cs,
    input         [ 7:0] snd_data,
    output        [14:0] index_addr, desc_addr,
    output        [16:0] gfx_addr, obj_addr,
    output        [13:0] text_addr,
    output        [14:0] bg1_addr,
    input         [ 7:0] index_byte, tile_data, gfx_data, obj_data, text_data, bg1_data,
    output        [ 8:0] h, v,
    output               csync_n, valid, flip,
    output        [11:0] dac,
    output signed [15:0] fm,
    output        [ 7:0] psg_a, psg_b, psg_c,
    output               sample,
    output        [ 7:0] debug_view
);

wire [15:0] addr;
wire [12:0] dma_addr;
wire [ 9:0] list_addr;
wire [ 7:0] ly, dout, video_q, vl, ram_dout, command;
wire        rd_n, wr_n, mreq_n, busrq_n, busak_n, sampled_wait_n;
wire        snd_cs, flip_cs, video_cs, snd_rst, ym_cen, copy_cen, list_we, start;
reg         sample_mreq, mreq_a, mreq_b, clear_l;

assign sampled_wait_n = mreq_a || !mreq_b;
assign start          = !rst && v == 9'd496 && !clear_l;
assign ym_cen         = rst || (pxl_cen && &h[1:0]);

always @(posedge clk) begin
    sample_mreq <= !rst && cen;
    clear_l     <= !rst && v == 9'd496;
    if (rst) begin
        mreq_a <= 1;
        mreq_b <= 1;
    end else if (sample_mreq) begin
        mreq_a <= mreq_n;
        mreq_b <= mreq_a;
    end
end

jtargus_timer u_timer(
    .rst        ( rst      ),
    .clk        ( clk      ),
    .pxl_cen    ( pxl_cen  ),
    .v_active   (          ),
    .csync_n    ( csync_n  ),
    .h          ( h        ),
    .v          ( v        ),
    .ly         ( ly       ),
    .h_window_n (          ),
    .h8_l       (          ),
    .copy_cen   ( copy_cen ),
    .line_cen   (          ),
    .frame_cen  (          )
);

wire [12:0] ram_addr;
wire        ram_we;

jtframe_ram #(.AW(13)) u_work(
    .clk  ( clk      ),
    .cen  ( 1'b1     ),
    .addr ( ram_addr ),
    .data ( dout     ),
    .we   ( ram_we   ),
    .q    ( ram_dout )
);

jtargus_main u_main(
    .rst        ( rst                      ),
    .clk        ( clk                      ),
    .cen        ( cen                      ),
    .dip_pause  ( 1'b1       ),
    .irq_a      ( v[7]                     ),
    .vec4       ( !v[8]                    ),
    .wait_n     ( wait_n && sampled_wait_n ),
    .busrq_n    ( busrq_n                  ),
    .busak_n    ( busak_n                  ),
    .dma_addr   ( dma_addr                 ),
    .ram_addr   ( ram_addr  ),
    .ram_we     ( ram_we    ),
    .ram_dout   ( ram_dout                 ),
    .sys        ( sys                      ),
    .joy1       ( joy1                     ),
    .joy2       ( joy2                     ),
    .dsw1       ( dsw1                     ),
    .dsw2       ( dsw2                     ),
    .main_addr  ( rom_addr                 ),
    .main_cs    ( rom_cs                   ),
    .main_data  ( rom_data                 ),
    .video_data ( video_q                  ),
    .video_cs   ( video_cs                 ),
    .addr       ( addr                     ),
    .dout       ( dout                     ),
    .mreq_n     ( mreq_n                   ),
    .rd_n       ( rd_n                     ),
    .wr_n       ( wr_n                     ),
    .snd_cs     ( snd_cs                   ),
    .flip_cs    ( flip_cs                  )
);

jtargus_flip u_flip(
    .rst     ( rst      ),
    .clk     ( clk      ),
    .flip_cs ( flip_cs  ),
    .d7      ( dout[7]  ),
    .flip    ( flip     )
);

jtargus_ctrl u_ctrl(
    .clk     ( clk      ),
    .rst     ( rst      ),
    .snd_cs  ( snd_cs   ),
    .flip_cs ( flip_cs  ),
    .din     ( dout     ),
    .command ( command  ),
    .snd_rst ( snd_rst  )
);

jtargus_sound u_sound(
    .rst        ( snd_rst    ),
    .clk        ( clk        ),
    .cen        ( snd_cen    ),
    .ym_cen     ( ym_cen     ),
    .command    ( command    ),
    .rom_addr   ( snd_addr   ),
    .rom_cs     ( snd_rom_cs ),
    .rom_data   ( snd_data   ),
    .fm         ( fm         ),
    .psg_a      ( psg_a      ),
    .psg_b      ( psg_b      ),
    .psg_c      ( psg_c      ),
    .sample     ( sample     ),
    .st_dout    ( debug_view )
);

jtargus_objdma u_objdma(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .cen       ( copy_cen  ),
    .start     ( start     ),
    .busak_n   ( busak_n   ),
    .busrq_n   ( busrq_n   ),
    .dma_addr  ( dma_addr  ),
    .list_addr ( list_addr ),
    .list_we   ( list_we   )
);

jtargus_obj_ref u_obj(
    .rst          ( rst        ),
    .clk          ( clk        ),
    .pxl_cen      ( pxl_cen    ),
    .h            ( h          ),
    .v            ( v          ),
    .ly           ( ly         ),
    .flip         ( flip       ),
    .step_inhibit ( 1'b0       ),
    .list_we      ( list_we    ),
    .list_addr    ( list_addr  ),
    .list_data    ( ram_dout   ),
    .rom_addr     ( obj_addr   ),
    .rom_data     ( obj_data   ),
    .vl           ( vl         )
);

jtargus_video_ref u_video(
    .rst        ( rst               ),
    .clk        ( clk               ),
    .pxl_cen    ( pxl_cen           ),
    .h          ( h                 ),
    .v          ( v                 ),
    .ly         ( ly                ),
    .flip       ( flip              ),
    .wr         ( video_cs && !wr_n ),
    .addr       ( addr[12:0]        ),
    .din        ( dout              ),
    .dout       ( video_q           ),
    .vl         ( vl                ),
    .index_addr ( index_addr        ),
    .desc_addr  ( desc_addr         ),
    .gfx_addr   ( gfx_addr          ),
    .index_byte ( index_byte        ),
    .tile_data  ( tile_data         ),
    .gfx_data   ( gfx_data          ),
    .text_addr  ( text_addr         ),
    .text_data  ( text_data         ),
    .bg1_addr   ( bg1_addr          ),
    .bg1_data   ( bg1_data          ),
    .dac        ( dac               ),
    .valid      ( valid             )
);

endmodule
