/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_main(
    input             rst, clk, cen, vblank, snd_tick,
    output     [15:0] addr, snd_addr,
    output     [ 7:0] dout, snd_dout,
    output            rom_cs, sndrom_cs,
    input             rom_ok, snd_rom_ok,
    input      [ 7:0] rom_data, snd_rom_data, tx_data, obj_data, share_data,
    input      [ 7:0] wsg_data, snd_wsg_data,
    input             io_run, service, test_mode, cabinet,
    input      [ 4:0] right1, right2,
    input      [ 3:0] left1, left2,
    input      [ 1:0] start, coin,
    input      [ 7:0] dsw1, dsw2,
    output            flip,
    output            tx_we, obj_we, share_we, wsg_we, snd_wsg_we,
    output reg        sub_rst, snd_rst, pal_bank
);

wire vma, rnw, snd_vma, snd_rnw, step, snd_step;
wire irq, ack, snd_irq, snd_ack;
wire tx_cs, obj_cs, share_cs, wsg_cs, sndwsg_cs;
wire irq_cs, subrst_cs, sndrst_cs, pal_cs;
wire [2:0] io_cs, io_we;
wire [7:0] io_data;
reg irq_en;

reg [7:0] din, snd_din;
always @(posedge clk) begin
    din     <= rom_cs   ? rom_data :
               tx_cs    ? tx_data :
               obj_cs   ? obj_data :
               share_cs ? share_data :
               wsg_cs   ? wsg_data :
               |io_cs   ? io_data : 8'd0;
    snd_din <= sndrom_cs ? snd_rom_data :
               sndwsg_cs ? snd_wsg_data : 8'd0;
end

wire wr = !rst && step && !rnw;
assign tx_we      = wr && tx_cs;
assign obj_we     = wr && obj_cs;
assign share_we   = wr && share_cs;
assign wsg_we     = wr && wsg_cs;
assign snd_wsg_we = !snd_rst && snd_step && !snd_rnw && sndwsg_cs;
assign io_we      = {3{wr}} & io_cs;

always @(posedge clk) begin
    if( rst ) begin
        sub_rst  <= 1;
        snd_rst  <= 1;
        pal_bank <= 0;
        irq_en   <= 0;
    end else if( step ) begin
        if( subrst_cs ) sub_rst  <=  addr[11];
        if( sndrst_cs ) snd_rst  <=  addr[11];
        if( pal_cs    ) pal_bank <=  addr[0];
        if( irq_cs    ) irq_en   <= ~addr[11];
    end
end

jtliblra_io u_io(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .run       ( io_run    ),
    .addr      ( addr[5:0] ),
    .we        ( io_we     ),
    .din       ( dout[3:0] ),
    .dout      ( io_data   ),
    .right1    ( right1    ),
    .right2    ( right2    ),
    .left1     ( left1     ),
    .left2     ( left2     ),
    .start     ( start     ),
    .coin      ( coin      ),
    .service   ( service   ),
    .test_mode ( test_mode ),
    .cabinet   ( cabinet   ),
    .dsw1      ( dsw1      ),
    .dsw2      ( dsw2      ),
    .flip      ( flip      )
);

jtframe_edge u_irq(
    .rst    ( rst              ),
    .clk    ( clk              ),
    .edgeof ( vblank && irq_en ),
    .clr    ( ack              ),
    .q      ( irq              )
);

jtframe_edge u_snd_irq(
    .rst    ( snd_rst  ),
    .clk    ( clk      ),
    .edgeof ( snd_tick ),
    .clr    ( snd_ack  ),
    .q      ( snd_irq  )
);

jtliblra_decode u_decode(
    .addr      ( addr      ),
    .snd_addr  ( snd_addr  ),
    .vma       ( vma       ),
    .rnw       ( rnw       ),
    .snd_vma   ( snd_vma   ),
    .snd_rnw   ( snd_rnw   ),
    .tx_cs     ( tx_cs     ),
    .obj_cs    ( obj_cs    ),
    .share_cs  ( share_cs  ),
    .wsg_cs    ( wsg_cs    ),
    .io_cs     ( io_cs     ),
    .rom_cs    ( rom_cs    ),
    .irq_cs    ( irq_cs    ),
    .subrst_cs ( subrst_cs ),
    .sndrst_cs ( sndrst_cs ),
    .pal_cs    ( pal_cs    ),
    .sndrom_cs ( sndrom_cs ),
    .sndwsg_cs ( sndwsg_cs )
);

jtframe_sys6809 #(
    .RAM_AW ( 0 )
) u_main(
    .rstn     ( ~rst   ),
    .clk      ( clk    ),
    .cen      ( cen    ),
    .cpu_cen  ( step   ),
    .nIRQ     ( ~irq   ),
    .nFIRQ    ( 1'b1   ),
    .nNMI     ( 1'b1   ),
    .irq_ack  ( ack    ),
    .bus_busy ( 1'b0   ),
    .A        ( addr   ),
    .RnW      ( rnw    ),
    .VMA      ( vma    ),
    .ram_cs   ( 1'b0   ),
    .rom_cs   ( rom_cs ),
    .rom_ok   ( rom_ok ),
    .ram_dout (        ),
    .cpu_dout ( dout   ),
    .cpu_din  ( din    )
);

jtframe_sys6809 #(
    .RAM_AW ( 0 )
) u_sound(
    .rstn     ( ~snd_rst   ),
    .clk      ( clk        ),
    .cen      ( cen        ),
    .cpu_cen  ( snd_step   ),
    .nIRQ     ( ~snd_irq   ),
    .nFIRQ    ( 1'b1       ),
    .nNMI     ( 1'b1       ),
    .irq_ack  ( snd_ack    ),
    .bus_busy ( 1'b0       ),
    .A        ( snd_addr   ),
    .RnW      ( snd_rnw    ),
    .VMA      ( snd_vma    ),
    .ram_cs   ( 1'b0       ),
    .rom_cs   ( sndrom_cs  ),
    .rom_ok   ( snd_rom_ok ),
    .ram_dout (            ),
    .cpu_dout ( snd_dout   ),
    .cpu_din  ( snd_din    )
);

endmodule
