/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_decode(
    input      [15:0] addr, snd_addr,
    input             vma, rnw, snd_vma, snd_rnw,
    output            tx_cs, obj_cs, share_cs, wsg_cs,
    output     [ 2:0] io_cs,
    output            rom_cs, irq_cs, subrst_cs, sndrst_cs, pal_cs,
    output            sndrom_cs, sndwsg_cs
);

wire wr = vma && !rnw;

assign tx_cs     = vma && addr[15:11]==0;
assign obj_cs    = vma && addr[15:13]==0 && |addr[12:11];
assign share_cs  = vma && addr[15:11]==5'h05;
assign wsg_cs    = vma && addr[15:10]==6'h18;
assign io_cs[0]  = vma && addr[15:4]==12'h680;
assign io_cs[1]  = vma && addr[15:4]==12'h681;
assign io_cs[2]  = vma && addr[15:4]==12'h682;
assign rom_cs    = vma && rnw && addr[15];
assign irq_cs    = wr && addr[15:12]==7;
assign subrst_cs = wr && addr[15:12]==8;
assign sndrst_cs = wr && addr[15:12]==9;
assign pal_cs    = wr && addr[15:1]==15'h5000;
assign sndrom_cs = snd_vma && snd_rnw && &snd_addr[15:13];
assign sndwsg_cs = snd_vma && snd_addr[15:10]==0;

endmodule
