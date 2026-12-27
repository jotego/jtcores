/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

wire snd_rst = u_board.snd_rst;
wire [7:0] command = u_board.command;
wire [13:0] snd_addr;
wire snd_rom_cs, csync_n, sample;
wire signed [15:0] fm;
wire [7:0] psg_a, psg_b, psg_c, debug_view;

jtargus_board u_board(
    .joy2       ( 8'hff            ),
    .dsw2       ( 8'hff            ),
    .flip       ( map_flip         ),
    .snd_data   ( u_sound.rom_data ),
    .snd_cen    ( u_sound.cen      ),
    .*
);

assign v_clear_n      = v != clear_v;
assign busrq_n        = u_board.busrq_n;
assign busak_n        = u_board.busak_n;
assign sampled_wait_n = u_board.sampled_wait_n;
assign dma_addr       = u_board.dma_addr;
assign list_we        = u_board.list_we;
assign list_addr      = u_board.list_addr;
assign ram_dout       = u_board.ram_dout;
assign addr           = u_board.addr;
assign din            = u_board.u_main.din;
assign dout           = u_board.dout;
assign ack            = u_board.u_main.ack;
assign int_n          = u_board.u_main.int_n;
assign bank           = u_board.u_main.bank;
assign bank_cs        = u_board.u_main.bank_cs;
assign snd_cs         = u_board.snd_cs;
assign video_cs       = u_board.video_cs;
assign video_q        = u_board.video_q;
assign read           = busak_n && !u_board.mreq_n && !u_board.rd_n;
assign write          = busak_n && !u_board.mreq_n && !u_board.wr_n;
assign fetch          = read && !u_board.u_main.m1_n;
assign vl             = u_board.vl;
assign pal_addr       = u_board.u_video.u_bg0.pal_addr;
assign priority_addr  = u_board.u_video.u_palette.pal_addr;
assign text_px        = u_board.u_video.text_px;
assign tile_px        = u_board.u_video.tile_px;
assign tile_valid     = u_board.u_video.tile_valid;

always @(posedge clk) begin
    if (!rst) begin
        assert (start == u_board.start);
        assert (follow_cpu && enable_irq && !invert_phase);
        assert (u_board.flip_cs == (write && addr[15:8] == 8'hc2 && addr[1:0] == 1));
        assert ($onehot0({ack, rom_cs, u_board.u_main.ram_cs, video_cs, u_board.u_main.port_cs, snd_cs, u_board.flip_cs, bank_cs}));
        assert (busak_n || !(ack || rom_cs || u_board.u_main.ram_cs || video_cs || u_board.u_main.port_cs || snd_cs || u_board.flip_cs || bank_cs));
        assert (!(read && write));
        if (pxl_cen && h[0] && u_board.u_obj.v_in && u_board.u_obj.dc == 8'hf7)
            assert (u_board.u_obj.slot == 3'd7);
    end
end
