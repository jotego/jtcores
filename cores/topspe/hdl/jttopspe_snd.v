/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_snd(
    input                rst, clk,
    input                snd_cen, fm_half_cen, pcm_cen,

    input                main_cs, main_addr, main_rnw,
    input         [ 3:0] main_dout,
    output        [ 3:0] main_din,

    output        [16:0] rom_addr,
    output               rom_cs,
    input         [ 7:0] rom_data,
    input                rom_ok,

    output        [11:0] ram_addr,
    output        [ 7:0] ram_din,
    output               ram_we,
    input         [ 7:0] ram_dout,

    output        [15:0] adpcm0_addr, adpcm1_addr,
    output               adpcm0_cs, adpcm1_cs,
    input         [ 7:0] adpcm0_data, adpcm1_data,
    input                adpcm0_ok, adpcm1_ok,

    output signed [15:0] fm_l, fm_r,
    output signed [11:0] pcm0, pcm1
);

wire [15:0] addr;
wire [ 7:0] dout, fm_dout, ctc_dout;
wire [ 3:0] ciu_dout;
wire        mreq_n, iorq_n, rd_n, wr_n, rfsh_n, m1_n;
wire        nmi_n, z80_reset, irq_n, ct1, ct2, tick0, tick1;
wire signed [15:0] fm_raw_l, fm_raw_r;
wire signed [11:0] pcm_raw0, pcm_raw1;
reg  [ 7:0] vol_l, vol_r, vol0, vol1;
reg         wr_l;

wire        mem = !mreq_n && rfsh_n;
wire        wr = !wr_n && wr_l;
wire        ram_cs = mem && addr[15:12] == 4'h8;
wire        fm_cs  = mem && addr[15:1] == 15'h4800;
wire        ciu_cs = mem && addr[15:1] == 15'h5000 && (!rd_n || !wr_n);
wire        ctc_cs = !iorq_n && m1_n && addr[7:0] == 8'd0;
wire [16:0] bank_addr = {!(ct1 || ct2), ct2, ct1, addr[13:0]};
wire [ 7:0] din = rom_cs ? rom_data :
                  ram_cs ? ram_dout :
                  fm_cs ? fm_dout :
                  ciu_cs && addr[0] ? {4'd0, ciu_dout} :
                  ctc_cs ? ctc_dout : 8'hff;

assign rom_cs = mem && !addr[15] && !rd_n;
assign rom_addr = addr[14] ? bank_addr : {3'd0, addr[13:0]};
assign ram_addr = addr[11:0];
assign ram_din  = dout;
assign ram_we   = ram_cs && wr;

wire signed [15:0] pcm0_scaled = attenuate({pcm_raw0, 4'd0}, vol0);
wire signed [15:0] pcm1_scaled = attenuate({pcm_raw1, 4'd0}, vol1);

assign fm_l = attenuate(fm_raw_l, vol_l);
assign fm_r = attenuate(fm_raw_r, vol_r);
assign pcm0 = pcm0_scaled[15:4];
assign pcm1 = pcm1_scaled[15:4];

function signed [15:0] attenuate(input signed [15:0] sound, input [7:0] volume);
    reg signed [ 9:0] gain;
    reg signed [24:0] scaled;
    begin
        gain = volume == 0 ? 10'sd0 : $signed({2'd0, volume}) + 10'sd1;
        scaled = sound * gain;
        attenuate = scaled[23:8];
    end
endfunction

always @(posedge clk) begin
    wr_l <= wr_n;
    if (rst) begin
        vol_l <= 8'hff;
        vol_r <= 8'hff;
        vol0  <= 8'hff;
        vol1  <= 8'hff;
    end else if (mem && wr) begin
        case (addr)
            16'hd000: vol0  <= dout;
            16'hd200: vol1  <= dout;
            16'hd400: vol_l <= dout;
            16'hd600: vol_r <= dout;
            default: ;
        endcase
    end
end

jtrastan_pc060 u_ciu(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .main_cen  ( 1'b1      ),
    .snd_cen   ( 1'b1      ),
    .main_dout ( main_dout ),
    .main_din  ( main_din  ),
    .main_addr ( main_addr ),
    .main_rnw  ( main_rnw  ),
    .main_cs   ( main_cs   ),
    .snd_dout  ( dout[3:0] ),
    .snd_din   ( ciu_dout  ),
    .snd_addr  ( addr[0]   ),
    .snd_rnw   ( wr_n      ),
    .snd_cs    ( ciu_cs    ),
    .snd_nmin  ( nmi_n     ),
    .snd_rst   ( z80_reset )
);

jtframe_z80_romwait u_cpu(
    .rst_n   ( !(rst || z80_reset) ),
    .clk     ( clk                 ),
    .cen     ( snd_cen             ),
    .cpu_cen (                     ),
    .int_n   ( irq_n               ),
    .nmi_n   ( nmi_n               ),
    .busrq_n ( 1'b1                ),
    .m1_n    ( m1_n                ),
    .mreq_n  ( mreq_n              ),
    .iorq_n  ( iorq_n              ),
    .rd_n    ( rd_n                ),
    .wr_n    ( wr_n                ),
    .rfsh_n  ( rfsh_n              ),
    .halt_n  (                     ),
    .busak_n (                     ),
    .A       ( addr                ),
    .din     ( din                 ),
    .dout    ( dout                ),
    .rom_cs  ( rom_cs              ),
    .rom_ok  ( rom_ok              )
);

jt51 u_fm(
    .rst    ( rst         ),
    .clk    ( clk         ),
    .cen    ( snd_cen     ),
    .cen_p1 ( fm_half_cen ),
    .cs_n   ( !fm_cs      ),
    .wr_n   ( wr_n        ),
    .a0     ( addr[0]     ),
    .din    ( dout        ),
    .dout   ( fm_dout     ),
    .ct1    ( ct1         ),
    .ct2    ( ct2         ),
    .irq_n  ( irq_n       ),
    .sample (             ),
    .left   ( fm_raw_l    ),
    .right  ( fm_raw_r    ),
    .xleft  (             ),
    .xright (             )
);

jttopspe_ctc u_ctc(
    .rst  ( rst          ),
    .clk  ( clk          ),
    .cen  ( snd_cen      ),
    .wr   ( ctc_cs && wr ),
    .din  ( dout         ),
    .dout ( ctc_dout     ),
    .tick ( tick1        )
);

jt5205_timing u_fixed_clock(
    .clk     ( clk     ),
    .cen     ( pcm_cen ),
    .sel     ( 2'd2    ),
    .cen_lo  ( tick0   ),
    .cen_mid (         ),
    .cenb_lo (         ),
    .vclk_o  (         )
);

jttopspe_adpcm u_pcm0(
    .rst      ( rst                              ),
    .clk      ( clk                              ),
    .tick     ( tick0                            ),
    .wr       ( mem && wr && addr[15:12] == 4'hb ),
    .cmd      ( addr[11:9]                       ),
    .din      ( dout                             ),
    .rom_addr ( adpcm0_addr                      ),
    .rom_cs   ( adpcm0_cs                        ),
    .rom_data ( adpcm0_data                      ),
    .rom_ok   ( adpcm0_ok                        ),
    .sound    ( pcm_raw0                         )
);

jttopspe_adpcm #(
    .LOOP ( 1 )
) u_pcm1(
    .rst      ( rst                              ),
    .clk      ( clk                              ),
    .tick     ( tick1                            ),
    .wr       ( mem && wr && addr[15:12] == 4'hc ),
    .cmd      ( addr[11:9]                       ),
    .din      ( dout                             ),
    .rom_addr ( adpcm1_addr                      ),
    .rom_cs   ( adpcm1_cs                        ),
    .rom_data ( adpcm1_data                      ),
    .rom_ok   ( adpcm1_ok                        ),
    .sound    ( pcm_raw1                         )
);

endmodule
