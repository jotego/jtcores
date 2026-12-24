/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

module sound(
    input       clk, rst, snd_cs, reset, h1_fall,
    input [7:0] command
);

localparam integer YM_DIV = `ARGUS_YM_DIV;

reg  [ 7:0] rom[0:16383];
reg  [ 7:0] rom_data, selected;
reg         snd_l, reset_l, wr_l, rd_l, ack_l, sample_l;
reg signed [15:0] fm_lo, fm_hi;
reg  [ 1:0] phase;
reg  [ 2:0] ym_phase;
wire [13:0] rom_addr;
wire [ 7:0] psg_a, psg_b, psg_c, debug_view;
wire signed [15:0] fm;
wire        sample, rom_cs, cen, ym_cen, ack;
`ifdef ARGUS_BOARD
`define SOUND_DUT boot.u_board.u_sound
`else
`define SOUND_DUT uut
`endif
wire [15:0] addr = `SOUND_DUT.addr;
wire [ 7:0] din = `SOUND_DUT.din, dout = `SOUND_DUT.dout;
wire        rd_n = `SOUND_DUT.rd_n, wr_n = `SOUND_DUT.wr_n, m1_n = `SOUND_DUT.m1_n, irq_n = `SOUND_DUT.irq_n;
wire        ram_cs = `SOUND_DUT.ram_cs, latch_cs = `SOUND_DUT.latch_cs, ym_cs = `SOUND_DUT.ym_cs;
reg         irq_n_l;
integer irq_edges, ack_b_only, b_returns, b_clears;
integer commands, reads, interrupts, keys, fm_samples, psg_samples, timer_a_clears, resets;

initial $readmemh("ag01.hex", rom);

assign cen      = rst || phase == 2;
assign ym_cen   = rst || (YM_DIV == 8 ? h1_fall : ym_phase == 3'(YM_DIV-1));
assign ack      = !`SOUND_DUT.iorq_n && !m1_n;

always @(posedge clk) begin
    if (rom_cs) rom_data <= rom[rom_addr];
    if (rst) begin
        phase    <= 0;
        ym_phase <= 0;
        snd_l    <= 0;
        reset_l  <= 1;
        commands <= 0;
        resets   <= 0;
    end else begin
        phase    <= cen    ? 0 : phase+1'd1;
        ym_phase <= ym_phase == 3'(YM_DIV-1) ? 0 : ym_phase+1'd1;
        if (YM_DIV == 8) assert (h1_fall == (ym_phase == 7));
        snd_l   <= snd_cs;
        reset_l <= reset;
        if (snd_l && !snd_cs) commands <= commands+1;
        if (reset && !reset_l) resets <= resets+1;
    end
end

always @(posedge clk) begin
    if (rst || reset) begin
        ack_l       <= 0;
        rd_l        <= 0;
        wr_l        <= 0;
        selected    <= 0;
        fm_lo       <= 16'sh7fff;
        fm_hi       <= 16'sh8000;
        sample_l    <= 0;
        reads       <= 0;
        timer_a_clears <= 0;
        interrupts  <= 0;
        irq_n_l     <= 1;
        irq_edges   <= 0;
        ack_b_only  <= 0;
        b_returns   <= 0;
        b_clears    <= 0;
        keys        <= 0;
        fm_samples  <= 0;
        psg_samples <= 0;
    end else begin
        assert (rd_n || wr_n);
        assert ($onehot0({rom_cs, ram_cs, latch_cs, ym_cs}));
        sample_l <= sample;
        rd_l  <= !rd_n;
        wr_l  <= !wr_n;
        ack_l <= ack;
        irq_n_l <= irq_n;
        if (!irq_n && irq_n_l) irq_edges <= irq_edges+1;
        if (ack && !ack_l) begin
            interrupts <= interrupts+1;
            if (debug_view[3:2] == 2'b10) ack_b_only <= ack_b_only+1;
        end
        if (rom_cs && !m1_n && !rd_n && !rd_l) begin
            if (addr == 16'h007b) b_returns <= b_returns+1;
            if (addr == 16'h007c) b_clears  <= b_clears+1;
        end
        if (latch_cs && !rd_l) reads <= reads+1;
        if (ym_cs && !wr_n && !wr_l) begin
            if (!addr[0]) begin
                selected <= dout;
            end else begin
                if (selected == 8'h28 && |dout[7:4]) keys <= keys+1;
                if (selected == 8'h27 && dout[4] && dout[2] && dout[0]) timer_a_clears <= timer_a_clears+1;
            end
        end
        if (sample && !sample_l && keys != 0) begin
            if (fm < fm_lo) fm_lo <= fm;
            if (fm > fm_hi) fm_hi <= fm;
            if (fm != 0) fm_samples <= fm_samples+1;
            if (|{psg_a,psg_b,psg_c}) psg_samples <= psg_samples+1;
        end
    end
end

final begin
    $display("Audio Z80=4 MHz YM=12/%0d MHz commands=%0d resets=%0d reads=%0d IRQacks=%0d activeClearA=%0d keys=%0d FM=%0d PSG=%0d range=%0d..%0d",
        YM_DIV, commands, resets, reads, interrupts, timer_a_clears, keys, fm_samples, psg_samples, fm_lo, fm_hi);
    $display("Audio since last reset: IRQ edges=%0d B-only ACKs=%0d fetches at 007B=%0d 007C=%0d",
        irq_edges, ack_b_only, b_returns, b_clears);
    if (commands==0 || resets==0 || reads==0 || interrupts==0 || timer_a_clears<2 || keys==0 || fm_samples<2 || fm_lo>=fm_hi)
        $fatal(1, "Incomplete sound startup or silent FM output");
end

`ifdef ARGUS_BOARD
assign rom_addr   = boot.snd_addr;
assign rom_cs     = boot.snd_rom_cs;
assign fm         = boot.fm;
assign psg_a      = boot.psg_a;
assign psg_b      = boot.psg_b;
assign psg_c      = boot.psg_c;
assign sample     = boot.sample;
assign debug_view = boot.debug_view;
always @(posedge clk) if (!rst) assert (`SOUND_DUT.ym_cen == ym_cen);
`else
jtargus_sound uut(
    .rst        ( reset      ),
    .clk        ( clk        ),
    .cen        ( cen        ),
    .ym_cen     ( ym_cen     ),
    .command    ( command    ),
    .rom_addr   ( rom_addr   ),
    .rom_cs     ( rom_cs     ),
    .rom_data   ( rom_data   ),
    .fm         ( fm         ),
    .psg_a      ( psg_a      ),
    .psg_b      ( psg_b      ),
    .psg_c      ( psg_c      ),
    .sample     ( sample     ),
    .st_dout    ( debug_view )
);

`endif
`undef SOUND_DUT

endmodule
