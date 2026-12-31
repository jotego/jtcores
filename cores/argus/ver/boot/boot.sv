/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

module boot(
    input             rst, clk, pxl_cen, cen, enable_irq, invert_phase,
    input             wait_n, start,
    input      [ 8:0] clear_v,
    output            busrq_n, list_we, v_clear_n, sampled_wait_n,
    output     [ 9:0] list_addr,
    output     [12:0] dma_addr,
    output     [ 7:0] ram_dout,
    input      [ 7:0] sys, joy1, rom_data, video_data,
    output     [ 8:0] h, v,
    output            busak_n, ack, int_n, fetch,
    output            read, write, video_cs, snd_cs, bank_cs,
    output     [ 2:0] bank,
    output     [16:0] rom_addr,
    output            rom_cs,
    output     [15:0] addr,
    output     [ 7:0] dout, din,
    input             follow_cpu, force_flip,
    input      [ 7:0] dsw1,
    output            map_flip,
    input      [ 7:0] index_byte, tile_data, gfx_data,
    output     [14:0] index_addr, desc_addr,
    output     [16:0] gfx_addr,
`ifdef ARGUS_OBJECTS
    input      [ 7:0] obj_data,
    output     [16:0] obj_addr,
    output     [ 7:0] vl,
`endif
`ifdef ARGUS_VIDEO
    input      [ 7:0] text_data, bg1_data,
    output     [13:0] text_addr,
    output     [14:0] bg1_addr,
    output     [ 7:0] text_px, tile_px, video_q,
    output     [ 9:0] priority_addr,
    output            tile_valid, valid,
    output     [11:0] dac,
`endif
    output     [ 7:0] pal_addr
);

`ifdef ARGUS_BOARD
`include "board.svh"
`else
wire rd_n, wr_n, irq_a, vec4, copy_cen, flip_cs;
wire [7:0] ly;
reg  sample_mreq, mreq_a, mreq_b;
wire reg26_q0, snd_rst;
wire [7:0] command;
assign v_clear_n = v != clear_v;

assign irq_a = enable_irq && (invert_phase ? !v[8] : v[7]);
assign vec4  = enable_irq && (invert_phase ? &v[8:7] : !v[8]);
assign sampled_wait_n = mreq_a || !mreq_b;
assign ack   = u_main.ack;
assign int_n = u_main.int_n;
assign din   = u_main.din;
assign bank  = u_main.bank;
assign bank_cs = u_main.bank_cs;
assign read  = busak_n && !u_main.mreq_n && !rd_n;
assign write = busak_n && !u_main.mreq_n && !wr_n;
assign fetch = read && !u_main.m1_n;
assign map_flip = follow_cpu ? reg26_q0 : force_flip;

jtargus_flip u_flip(
    .rst     ( rst      ),
    .clk     ( clk      ),
    .flip_cs ( flip_cs  ),
    .d7      ( dout[7]  ),
    .flip    ( reg26_q0 )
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

always @(posedge clk) begin
    if (!rst) begin
        assert (flip_cs == (write && addr[15:8] == 8'hc2 && addr[1:0] == 1));
    end
end

always @(posedge clk) begin
    sample_mreq <= !rst && cen;
    if (rst) begin
        mreq_a <= 1;
        mreq_b <= 1;
    end else if (sample_mreq) begin
        mreq_a <= u_main.mreq_n;
        mreq_b <= mreq_a;
    end
    if (!rst) begin
        assert ($onehot0({ack, rom_cs, u_main.ram_cs, video_cs, u_main.port_cs, snd_cs, u_main.flip_cs, bank_cs}));
        assert (busak_n || !(ack || rom_cs || u_main.ram_cs || video_cs || snd_cs || u_main.flip_cs || bank_cs || u_main.port_cs));
        assert (!(read && write));
    end
end

jtargus_timer u_timer(
    .rst        ( rst     ),
    .clk        ( clk     ),
    .pxl_cen    ( pxl_cen ),
    .v_active   (         ),
    .csync_n    (         ),
    .h          ( h       ),
    .v          ( v       ),
    .ly         ( ly      ),
    .h_window_n (         ),
    .h8_l       (         ),
    .copy_cen   ( copy_cen ),
    .line_cen   (         ),
    .frame_cen  (         )
);

`ifdef ARGUS_VIDEO
jtargus_video_ref u_video(
    .v           ( v                                        ),
    .text_addr   ( text_addr                                ),
    .text_data   ( text_data                                ),
    .bg1_addr    ( bg1_addr                                 ),
    .bg1_data    ( bg1_data                                 ),
    .vl          ( vl                                       ),
    .dac         ( dac                                      ),
    .valid       ( valid                                    ),
    .dout        ( video_q                                  ),
    .wr          ( video_cs && write                        ),
    .addr        ( addr[12:0]                               ),
`else
jtargus_bg0 u_bg0(
    .scroll_wr   ( video_cs && write && (addr & 16'hff18) == 16'hc300 ),
    .addr        ( addr[1:0]                                ),
    .map_addr    (                                          ),
    .pal_addr    ( pal_addr                                 ),
`endif
    .rst         ( rst                                      ),
    .clk         ( clk                                      ),
    .pxl_cen     ( pxl_cen                                  ),
    .h           ( h                                        ),
    .ly          ( ly                                       ),
    .flip        ( map_flip                                 ),
    .din         ( dout                                     ),
    .index_addr  ( index_addr                               ),
    .desc_addr   ( desc_addr                                ),
    .gfx_addr    ( gfx_addr                                 ),
    .index_byte  ( index_byte                               ),
    .tile_data   ( tile_data                                ),
    .gfx_data    ( gfx_data                                 )
);

`ifdef ARGUS_VIDEO
assign pal_addr      = u_video.u_bg0.pal_addr;
assign priority_addr = u_video.u_palette.pal_addr;
assign text_px       = u_video.text_px;
assign tile_px       = u_video.tile_px;
assign tile_valid    = u_video.tile_valid;
`endif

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

`ifdef ARGUS_OBJECTS
jtargus_obj_ref u_obj(
    .rst          ( rst        ),
    .clk          ( clk        ),
    .pxl_cen      ( pxl_cen    ),
    .h            ( h          ),
    .v            ( v          ),
    .ly           ( ly         ),
    .flip         ( map_flip   ),
    .step_inhibit ( 1'b0       ),
    .list_we      ( list_we    ),
    .list_addr    ( list_addr  ),
    .list_data    ( ram_dout   ),
    .rom_addr     ( obj_addr   ),
    .rom_data     ( obj_data   ),
    .vl           ( vl         )
);

always @(posedge clk) begin
    if (!rst && pxl_cen && h[0] && u_obj.v_in && u_obj.dc == 8'hf7)
        assert (u_obj.slot == 3'd7);
end
`endif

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
    .rst        ( rst        ),
    .clk        ( clk        ),
    .cen        ( cen        ),
    .dip_pause  ( 1'b1       ),
    .irq_a      ( irq_a      ),
    .vec4       ( vec4       ),
    .wait_n     ( wait_n && sampled_wait_n ),
    .busrq_n    ( busrq_n    ),
    .busak_n    ( busak_n    ),
    .dma_addr   ( dma_addr   ),
    .ram_addr   ( ram_addr  ),
    .ram_we     ( ram_we    ),
    .ram_dout   ( ram_dout   ),
    .sys        ( sys        ),
    .joy1       ( joy1       ),
    .joy2       ( 8'hff      ),
    .dsw1       ( dsw1       ),
    .dsw2       ( 8'hff      ),
    .main_addr  ( rom_addr   ),
    .main_cs    ( rom_cs     ),
    .main_data  ( rom_data   ),
`ifdef ARGUS_VIDEO
    .video_data ( video_q ),
`else
    .video_data ( video_data ),
`endif
    .video_cs   ( video_cs   ),
    .addr       ( addr       ),
    .dout       ( dout       ),
    .rd_n       ( rd_n       ),
    .mreq_n     (            ),
    .wr_n       ( wr_n       ),
    .snd_cs     ( snd_cs     ),
    .flip_cs    ( flip_cs    )
);

`endif

`ifdef ARGUS_YM_DIV
reg [7:0] expected_cmd;
reg       cmd_valid, writing;
wire      cmd_write = write && addr[15:8] == 8'hc2 && addr[1:0] == 0;

always @(posedge clk) begin
    if (rst) begin
        cmd_valid <= 0;
        writing   <= 0;
    end else begin
        assert (snd_cs == cmd_write);
        writing <= cmd_write;
        if (cmd_write && !writing) expected_cmd <= dout;
        if (writing && !cmd_write) cmd_valid <= 1;
        if (cmd_valid && !writing && u_sound.latch_cs && !u_sound.reset)
            assert (u_sound.din == expected_cmd);
    end
end

wire h1_fall = pxl_cen && &h[1:0];

sound u_sound(
    .h1_fall   ( h1_fall ),
    .clk       ( clk     ),
    .rst       ( rst     ),
    .snd_cs    ( snd_cs  ),
    .reset     ( snd_rst ),
    .command   ( command )
);
`endif

endmodule
