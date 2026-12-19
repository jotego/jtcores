/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 3-4-2022 */

module jtrastan_snd(
    input                rst,
    input                clk,
    input                fm_cen,
    input                pcm_cen,
    input                opwolf, rbisland,
    input                dip_pause,

    // From main CPU
    input                main_cen,
    input                main_addr,
    input         [ 3:0] main_dout,
    output        [ 3:0] main_din,
    input                main_rnw,
    input                sn_rd,
    input                sn_we,

    output        [15:0] rom_addr,
    output reg           rom_cs,
    input                rom_ok,
    input         [ 7:0] rom_data,

    output reg    [18:0] pcm0_addr,
    output reg           pcm0_cs,
    input                pcm0_ok,
    input         [ 7:0] pcm0_data,
    output reg    [18:0] pcm1_addr,
    output reg           pcm1_cs,
    input                pcm1_ok,
    input         [ 7:0] pcm1_data,

    output reg signed [15:0] fm_l, fm_r,
    output reg signed [15:0] pcma_l, pcma_r,
    output reg signed [15:0] pcmb_l, pcmb_r,
    input         [ 7:0] debug_bus
);
`ifndef NOSOUND
wire               int_n;
wire        [15:0] A;
wire        [ 7:0] dout, fm_dout, ram_dout;
wire        [ 3:0] pc6_dout;
reg                opm_cs, ram_cs, pc6_cs;
reg                pcm0_rst, pcm1_rst, pcm_stop, pcm_start, pcm_addr_cs;
reg                pcm0_reg_cs, pcm1_reg_cs, total_vol1_cs, total_vol2_cs;
wire               m1_n, iorq_n, rd_n, wr_n, mreq_n, rfsh_n, nmi_n;
wire               ct1, ct2, vclk0, vclk1, pc6_rst;
wire               va_vol_we, vb_vol_we;
reg                nibble0, nibble1, vclk0_l, vclk1_l, snd_rstn;
reg                vclk0_pend, vclk1_pend;
wire        [ 3:0] pcm0_nibble, pcm1_nibble;
wire signed [15:0] opm_l, opm_r, pcm0_16, pcm1_16;
wire signed [15:0] opwolf_fml, opwolf_fmr, va_l, va_r, vb_l, vb_r;
wire signed [16:0] opm_sum;
wire        [ 1:0] opm_ovf;
wire signed [11:0] pcm0, pcm1;
reg         [15:0] pcm0_start, pcm0_end, pcm1_start, pcm1_end;
reg         [ 7:0] din;
wire               main_cs, rastan, fm_cen_g, pcm_cen_g, z80_cen;
wire               vclk0_edge, vclk1_edge;

assign main_cs     = sn_rd | sn_we;
assign rastan      = ~opwolf & ~rbisland;
assign fm_cen_g    = fm_cen  & dip_pause;
assign pcm_cen_g   = pcm_cen & dip_pause & ~rst;
assign pcm0_16     = { pcm0, 4'd0 };
assign pcm1_16     = { pcm1, 4'd0 };
assign opm_sum     = $signed({opm_l[15], opm_l}) + $signed({opm_r[15], opm_r});
assign opm_ovf     = opm_sum[16:15];
assign rom_addr    = A[14] ? { ct2, ct1, A[13:0]  } : A;
assign pcm0_nibble = !nibble0 ? pcm0_data[7:4] : pcm0_data[3:0];
assign pcm1_nibble = !nibble1 ? pcm1_data[7:4] : pcm1_data[3:0];
assign va_vol_we   = pcm0_reg_cs && !wr_n && A[2:0]==3'd5;
assign vb_vol_we   = pcm1_reg_cs && !wr_n && A[2:0]==3'd5;
assign vclk0_edge  = vclk0 && !vclk0_l;
assign vclk1_edge  = vclk1 && !vclk1_l;

always @(posedge clk, posedge rst) begin
    if( rst )
        snd_rstn <= 1'b0;
    else
        snd_rstn <= ~pc6_rst;
end

always @(posedge clk) begin
    if( !dip_pause ) begin
        {fm_l,   fm_r  } <= 32'd0;
        {pcma_l, pcma_r} <= 32'd0;
        {pcmb_l, pcmb_r} <= 32'd0;
    end else if( opwolf ) begin
        {fm_l,   fm_r  } <= {opwolf_fml, opwolf_fmr};
        {pcma_l, pcma_r} <= {va_l, va_r};
        {pcmb_l, pcmb_r} <= {vb_l, vb_r};
    end else if( rbisland ) begin
        {fm_l,   fm_r  } <= {opm_l, opm_r};
        {pcma_l, pcma_r} <= 32'd0;
        {pcmb_l, pcmb_r} <= 32'd0;
    end else begin
        fm_l   <= opm_ovf==2'b01 ? 16'sh7fff : opm_ovf==2'b10 ? 16'sh8000 : opm_sum[15:0];
        fm_r   <= opm_ovf==2'b01 ? 16'sh7fff : opm_ovf==2'b10 ? 16'sh8000 : opm_sum[15:0];
        {pcma_l, pcma_r} <= 32'd0;
        pcmb_l <= pcm0_16;
        pcmb_r <= pcm0_16;
    end
end

// Rastan has one 64 KiB ADPCM counter. Operation Wolf has two independent
// start/end controllers with 16-byte address granularity.
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        pcm0_addr  <= 0;
        pcm1_addr  <= 0;
        pcm0_start <= 0;
        pcm0_end   <= 0;
        pcm1_start <= 0;
        pcm1_end   <= 0;
        pcm0_cs    <= 0;
        pcm1_cs    <= 0;
        nibble0    <= 0;
        nibble1    <= 0;
        pcm0_rst   <= 1;
        pcm1_rst   <= 1;
        vclk0_l    <= 0;
        vclk1_l    <= 0;
        vclk0_pend <= 0;
        vclk1_pend <= 0;
    end else if( !snd_rstn ) begin
        pcm0_addr  <= 0;
        pcm1_addr  <= 0;
        pcm0_start <= 0;
        pcm0_end   <= 0;
        pcm1_start <= 0;
        pcm1_end   <= 0;
        pcm0_cs    <= 0;
        pcm1_cs    <= 0;
        nibble0    <= 0;
        nibble1    <= 0;
        pcm0_rst   <= 1;
        pcm1_rst   <= 1;
        vclk0_l    <= 0;
        vclk1_l    <= 0;
        vclk0_pend <= 0;
        vclk1_pend <= 0;
    end else begin
        vclk0_l <= vclk0;
        vclk1_l <= vclk1;

        if( (vclk0_pend || vclk0_edge) && !pcm0_rst ) begin
            if( pcm0_ok ) begin
                vclk0_pend <= 1'b0;
                if( opwolf && nibble0 && pcm0_addr + 19'd1 == {pcm0_end[14:0], 4'd0} ) begin
                    pcm0_cs  <= 1'b0;
                    pcm0_rst <= 1'b1;
                end else if( opwolf ) begin
                    {pcm0_addr, nibble0} <= {pcm0_addr, nibble0} + 20'd1;
                end else begin
                    pcm0_addr[18:16] <= 3'd0;
                    {pcm0_addr[15:0], nibble0} <= {pcm0_addr[15:0], nibble0} + 17'd1;
                end
            end else begin
                vclk0_pend <= 1'b1;
            end
        end

        if( (vclk1_pend || vclk1_edge) && !pcm1_rst ) begin
            if( pcm1_ok ) begin
                vclk1_pend <= 1'b0;
                if( nibble1 && pcm1_addr + 19'd1 == {pcm1_end[14:0], 4'd0} ) begin
                    pcm1_cs  <= 1'b0;
                    pcm1_rst <= 1'b1;
                end else begin
                    {pcm1_addr, nibble1} <= {pcm1_addr, nibble1} + 20'd1;
                end
            end else begin
                vclk1_pend <= 1'b1;
            end
        end

        if( pcm_addr_cs ) pcm0_addr[18:8] <= { 3'd0, dout };
        if( pcm_start ) begin
            pcm0_cs    <= 1'b1;
            pcm0_rst   <= 1'b0;
            nibble0    <= 1'b0;
            vclk0_pend <= 1'b0;
        end
        if( pcm_stop ) begin
            pcm0_cs        <= 1'b0;
            pcm0_rst       <= 1'b1;
            pcm0_addr[7:0] <= 8'd0;
            vclk0_pend     <= 1'b0;
        end
        if( pcm0_reg_cs && !wr_n ) begin
            case( A[2:0] )
                3'd0: pcm0_start[ 7:0] <= dout;
                3'd1: pcm0_start[15:8] <= dout;
                3'd2: pcm0_end[ 7:0]   <= dout;
                3'd3: pcm0_end[15:8]   <= dout;
                3'd4: begin
                    pcm0_addr  <= {pcm0_start[14:0], 4'd0};
                    pcm0_cs    <= 1'b1;
                    pcm0_rst   <= 1'b0;
                    nibble0    <= 1'b0;
                    vclk0_pend <= 1'b0;
                end
                3'd6: begin
                    pcm0_cs    <= 1'b0;
                    pcm0_rst   <= 1'b1;
                    vclk0_pend <= 1'b0;
                end
                default:;
            endcase
        end
        if( pcm1_reg_cs && !wr_n ) begin
            case( A[2:0] )
                3'd0: pcm1_start[ 7:0] <= dout;
                3'd1: pcm1_start[15:8] <= dout;
                3'd2: pcm1_end[ 7:0]   <= dout;
                3'd3: pcm1_end[15:8]   <= dout;
                3'd4: begin
                    pcm1_addr  <= {pcm1_start[14:0], 4'd0};
                    pcm1_cs    <= 1'b1;
                    pcm1_rst   <= 1'b0;
                    nibble1    <= 1'b0;
                    vclk1_pend <= 1'b0;
                end
                3'd6: begin
                    pcm1_cs    <= 1'b0;
                    pcm1_rst   <= 1'b1;
                    vclk1_pend <= 1'b0;
                end
                default:;
            endcase
        end
    end
end

always @* begin
    rom_cs        = !A[15] && !rd_n && !mreq_n && rfsh_n;
    ram_cs        = 0;
    opm_cs        = 0;
    pc6_cs        = 0;
    pcm_addr_cs   = 0;
    pcm_start     = 0;
    pcm_stop      = 0;
    pcm0_reg_cs   = 0;
    pcm1_reg_cs   = 0;
    total_vol1_cs = 0;
    total_vol2_cs = 0;
    if( !mreq_n && rfsh_n && A[15] ) begin
        case( A[14:12] )
            3'd0: ram_cs = 1;
            3'd1: opm_cs = 1;
            3'd2: pc6_cs = !rd_n || !wr_n;
            3'd3: if( opwolf )      pcm0_reg_cs   = 1;
                  else if( rastan ) pcm_addr_cs   = !wr_n;
            3'd4: if( opwolf )      pcm1_reg_cs   = 1;
                  else if( rastan ) pcm_start     = !wr_n;
            3'd5: if( opwolf )      total_vol1_cs = !wr_n;
                  else if( rastan ) pcm_stop      = !wr_n;
            3'd6: if( opwolf )      total_vol2_cs = !wr_n;
            default:;
        endcase
    end
end

always @(posedge clk) begin
    din <=  rom_cs ? rom_data :
            ram_cs ? ram_dout :
            opm_cs ? fm_dout  :
            pc6_cs ? { 4'hf, pc6_dout } :
            8'hff;
end

jtrastan_pc060_gp u_pc060(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .main_cen   ( main_cen  ),
    .snd_cen    ( z80_cen   ),
    .main_dout  ( main_dout ),
    .main_din   ( main_din  ),
    .main_addr  ( main_addr ),
    .main_rnw   ( main_rnw  ),
    .main_cs    ( main_cs   ),

    .snd_dout   ( dout[3:0] ),
    .snd_din    ( pc6_dout  ),
    .snd_addr   ( A[0]      ),
    .snd_rnw    ( wr_n      ),
    .snd_cs     ( pc6_cs    ),
    .in_port    ( opwolf ? { ~pcm1_rst, ~pcm0_rst } : 2'b00 ),
    .snd_nmin   ( nmi_n     ),
    .snd_rst    ( pc6_rst   )
);

jtframe_sysz80 u_cpu(
    .rst_n      ( snd_rstn  ),
    .clk        ( clk       ),
    .cen        ( fm_cen_g  ),
    .cpu_cen    ( z80_cen   ),
    .int_n      ( int_n     ),
    .nmi_n      ( nmi_n     ),
    .busrq_n    ( 1'b1      ),
    .m1_n       ( m1_n      ),
    .mreq_n     ( mreq_n    ),
    .iorq_n     ( iorq_n    ),
    .rd_n       ( rd_n      ),
    .wr_n       ( wr_n      ),
    .rfsh_n     ( rfsh_n    ),
    .halt_n     (           ),
    .busak_n    (           ),
    .A          ( A         ),
    .cpu_din    ( din       ),
    .cpu_dout   ( dout      ),
    .ram_dout   ( ram_dout  ),
    // ROM access
    .ram_cs     ( ram_cs    ),
    .rom_cs     ( rom_cs    ),
    .rom_ok     ( rom_ok    )
);
/* verilator tracing_off */
jtikaopm u_opm( // IKAOPM version used for sword sound
    .rst    ( ~snd_rstn ),
    .clk    ( clk       ),
    .cen    ( fm_cen_g  ),
    .cs_n   ( ~opm_cs   ),
    .rd_n   ( rd_n      ),
    .wr_n   ( wr_n      ),
    .a0     ( A[0]      ),
    .din    ( dout      ),
    .dout   ( fm_dout   ),
    .ct1    ( ct1       ),
    .ct2    ( ct2       ),
    .irq_n  ( int_n     ),
    .left   ( opm_l     ),
    .right  ( opm_r     )
);

jt5205 u_pcm0( // 8kHz, 4 bits/sample
    .rst    ( pcm0_rst    ),
    .rst_sys( rst         ),
    .clk    ( clk         ),
    .cen    ( pcm_cen_g   ),
    .sel    ( 2'b10       ),
    .din    ( pcm0_nibble ),
    .sound  ( pcm0        ),
    .sample (             ),
    .irq    (             ),
    .vclk_o ( vclk0       )
);

jt5205 u_pcm1( // 8kHz, 4 bits/sample
    .rst    ( pcm1_rst    ),
    .rst_sys( rst         ),
    .clk    ( clk         ),
    .cen    ( pcm_cen_g   ),
    .sel    ( 2'b10       ),
    .din    ( pcm1_nibble ),
    .sound  ( pcm1        ),
    .sample (             ),
    .irq    (             ),
    .vclk_o ( vclk1       )
);

jtopwolf_mix u_opwolf_mix(
    .rst         ( ~snd_rstn     ),
    .clk         ( clk           ),
    .va_vol_we   ( va_vol_we     ),
    .vb_vol_we   ( vb_vol_we     ),
    .spk1_vol_we ( total_vol1_cs ),
    .spk2_vol_we ( total_vol2_cs ),
    .din         ( dout          ),
    .fm_l        ( opm_l         ),
    .fm_r        ( opm_r         ),
    .va          ( pcm0_16       ),
    .vb          ( pcm1_16       ),
    .fm_lo       ( opwolf_fml    ),
    .fm_ro       ( opwolf_fmr    ),
    .va_l        ( va_l          ),
    .va_r        ( va_r          ),
    .vb_l        ( vb_l          ),
    .vb_r        ( vb_r          )
);
`else
assign main_din=0, rom_addr=0;
initial begin
    rom_cs=0;
    pcm0_addr=0;
    pcm1_addr=0;
    pcm0_cs=0;
    pcm1_cs=0;
    fm_l=0;   fm_r=0;
    pcma_l=0; pcma_r=0;
    pcmb_l=0; pcmb_r=0;
end
`endif
endmodule
