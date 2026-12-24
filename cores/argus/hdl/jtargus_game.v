/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_game(
    `include "jtframe_game_ports.inc"
);

wire [15:0] addr, layer_q;
wire [12:0] dma_addr;
wire [ 8:0] cpu_v;
wire [ 7:0] dout, command, sys, joy1, joy2, mmr_data, st_sound, st_video;
wire [ 3:0] reg_addr;
wire [ 1:0] late;
wire        rd_n, wr_n, mreq_n, busrq_n, busak_n, wait_n, irq_a, vec4;
wire        snd_cs_ctrl, flip_cs, video_cs, snd_rst, ym_cen;
wire        reg_cs, video_wr, sel_tx, sel_bg, sel_pal, sel_ink;
reg  [ 7:0] video_q;
reg  [ 1:0] missed;
reg         sample_mreq, mreq_a, mreq_b;

assign sys       = {coin[0],coin[1],4'hf,cab_1p[1:0]};
assign joy1      = {2'b11,joystick1};
assign joy2      = {2'b11,joystick2};
assign irq_a     = cpu_v[7];
assign vec4      = !cpu_v[8];
assign wait_n    = mreq_a || !mreq_b;
assign work_din  = dout;
assign reg_cs    = flip_cs || (video_cs && addr[12:8]==5'h03 && !addr[4] && addr[3:0]<=12);
assign reg_addr  = flip_cs ? 4'hf : {addr[3],addr[2] && addr[3],addr[1:0]};
assign video_wr  = video_cs && !wr_n;
assign sel_tx    = video_wr && addr[12:11]==2;
assign sel_bg    = video_wr && addr[12:11]==3;
assign sel_pal   = video_wr && addr[12:11]==1;
assign sel_ink   = video_wr && addr[12:8]==5'h04;
assign vram_addr = addr[10:1];
assign vram_din  = {2{dout}};
assign pal_addr  = addr[9:0];
assign ink_addr  = addr[6:0];
assign tx_we     = {2{sel_tx}}  & {addr[0],~addr[0]};
assign bg_we     = {2{sel_bg}}  & {addr[0],~addr[0]};
assign pal_we    = {2{sel_pal}} & {addr[10],~addr[10]};
assign ink_we    = {2{sel_ink}} & {addr[7],~addr[7]};
assign layer_q   = addr[11] ? bg_dout : tx_dout;
assign debug_view = debug_bus==8'h40 ? {6'd0,missed} : debug_bus[7] ? st_sound : st_video;

`ifdef JTFRAME_IOCTL_RD
assign ioctl_din = mmr_data;
`endif

always @* begin
    video_q = 8'hff;
    if (addr[12])
        video_q = addr[0] ? layer_q[15:8] : layer_q[7:0];
    else if (addr[11])
        video_q = addr[10] ? {pal_dout[15:12],4'hf} : pal_dout[7:0];
    else if (addr[12:8]==5'h04)
        video_q = addr[7] ? ink_dout[15:8] : ink_dout[7:0];
end

always @(posedge clk) begin
    missed      <= rst ? 2'd0 : missed | late;
    sample_mreq <= !rst && cpu_cen;
    if (rst) begin
        mreq_a <= 1;
        mreq_b <= 1;
    end else if (sample_mreq) begin
        mreq_a <= mreq_n;
        mreq_b <= mreq_a;
    end
end

jtargus_main u_main(
    .rst          ( rst             ),
    .clk          ( clk             ),
    .cen          ( cpu_cen         ),
    .dip_pause    ( dip_pause       ),
    .irq_a        ( irq_a           ),
    .vec4         ( vec4            ),
    .wait_n       ( wait_n          ),
    .busrq_n      ( busrq_n         ),
    .busak_n      ( busak_n         ),
    .dma_addr     ( dma_addr        ),
    .ram_addr     ( work_addr       ),
    .ram_we       ( work_we         ),
    .ram_dout     ( work_dout       ),
    .sys          ( sys             ),
    .joy1         ( joy1            ),
    .joy2         ( joy2            ),
    .dsw1         ( dipsw[7:0]      ),
    .dsw2         ( dipsw[15:8]     ),
    .main_addr    ( main_addr       ),
    .main_cs      ( main_cs         ),
    .main_data    ( main_data       ),
    .video_data   ( video_q         ),
    .video_cs     ( video_cs        ),
    .addr         ( addr            ),
    .dout         ( dout            ),
    .mreq_n       ( mreq_n          ),
    .rd_n         ( rd_n            ),
    .wr_n         ( wr_n            ),
    .snd_cs       ( snd_cs_ctrl     ),
    .flip_cs      ( flip_cs         )
);

jtargus_ctrl u_ctrl(
    .clk          ( clk             ),
    .rst          ( rst             ),
    .snd_cs       ( snd_cs_ctrl     ),
    .flip_cs      ( flip_cs         ),
    .din          ( dout            ),
    .command      ( command         ),
    .snd_rst      ( snd_rst         )
);

jtargus_sound u_sound(
    .rst          ( snd_rst         ),
    .clk          ( clk             ),
    .cen          ( sndcpu_cen      ),
    .ym_cen       ( ym_cen          ),
    .command      ( command         ),
    .rom_addr     ( snd_addr        ),
    .rom_cs       ( snd_cs          ),
    .rom_data     ( snd_data        ),
    .fm           ( fm              ),
    .psg_a        ( psga            ),
    .psg_b        ( psgb            ),
    .psg_c        ( psgc            ),
    .sample       (                 ),
    .st_dout      ( st_sound        )
);

jtargus_video u_video(
    .rst          ( rst             ),
    .clk          ( clk             ),
    .pxl_cen      ( pxl_cen         ),
    .HS           ( HS              ),
    .VS           ( VS              ),
    .LHBL         ( LHBL            ),
    .LVBL         ( LVBL            ),
    .cpu_v        ( cpu_v           ),
    .ym_cen       ( ym_cen          ),
    .flip         ( dip_flip        ),
    .reg_cs       ( reg_cs          ),
    .reg_addr     ( reg_addr        ),
    .cpu_wr_n     ( wr_n            ),
    .cpu_dout     ( dout            ),
    .busak_n      ( busak_n         ),
    .busrq_n      ( busrq_n         ),
    .dma_addr     ( dma_addr        ),
    .dma_data     ( work_dout       ),
    .charam_addr  ( charam_addr     ),
    .tile_addr    ( tile_addr       ),
    .color_addr   ( color_addr      ),
    .shade_addr   ( shade_addr      ),
    .charam_data  ( tx2charam_data  ),
    .tile_data    ( bg2tile_data    ),
    .color_data   ( pal2color_data  ),
    .shade_data   ( ink2shade_data  ),
    .fix_addr     ( fix_addr        ),
    .fix_cs       ( fix_cs          ),
    .fix_data     ( fix_data        ),
    .fix_ok       ( fix_ok          ),
    .scr_addr     ( scr_addr        ),
    .scr_cs       ( scr_cs          ),
    .scr_data     ( scr_data        ),
    .scr_ok       ( scr_ok          ),
    .back_addr    ( back_addr       ),
    .back_cs      ( back_cs         ),
    .back_data    ( back_data       ),
    .back_ok      ( back_ok         ),
    .idx_addr     ( idx_addr        ),
    .idx_cs       ( idx_cs          ),
    .idx_data     ( idx_data        ),
    .idx_ok       ( idx_ok          ),
    .desc_addr    ( desc_addr       ),
    .desc_cs      ( desc_cs         ),
    .desc_data    ( desc_data       ),
    .desc_ok      ( desc_ok         ),
    .obj_addr     ( obj_addr        ),
    .obj_cs       ( obj_cs          ),
    .obj_data     ( obj_data        ),
    .obj_ok       ( obj_ok          ),
    .red          ( red             ),
    .green        ( green           ),
    .blue         ( blue            ),
    .late         ( late            ),
    .debug_bus    ( debug_bus       ),
    .st_dout      ( st_video        ),
    .ioctl_addr   ( ioctl_addr[3:0] ),
    .ioctl_din    ( mmr_data        ),
    .gfx_en       ( gfx_en          )
);

endmodule
