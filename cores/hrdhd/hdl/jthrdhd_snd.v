/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_snd(
    input                rst, clk, cen6, cen_sound, cen_ay, cen_pcm, run,
    input        [ 5:0]  snd_en,
    input        [ 7:0]  sound_cmd,
    output reg   [ 7:0]  sound_reply,
    output       [14:0]  rom_addr,
    output               rom_cs,
    input                rom_ok,
    input        [ 7:0]  rom_data,
    output       [10:0]  ram_addr,
    output       [ 7:0]  ram_din,
    output               ram_we,
    input        [ 7:0]  ram_data,
    output       [14:0]  pcm_addr,
    output reg           pcm_cs,
    input                pcm_ok,
    input        [ 7:0]  pcm_data,
    output reg signed [15:0] snd,
    output               sample
);

wire mreq_n, rfsh_n, rd_n, wr_n, cpu_cen;
wire [15:0] a;
wire [ 7:0] cpu_dout;
reg  [ 7:0] cpu_din;
wire mem = !mreq_n && rfsh_n;
wire rd  = mem && !rd_n;
wire wr  = mem && !wr_n;
wire ram_cs = a[15:11] == 5'b11000;
wire fm_port = a[15:1] == 15'h5000;
wire fm_read = rd && (fm_port || a == 16'hc800);
wire ay_write = wr && a[15:1] == 15'h5001;
wire [7:0] fm_data, ay_a, ay_b;
wire ay_a_oe, ay_b_oe, ay_sample;
wire [9:0] ay_sound;
wire signed [10:0] ay_ac;
wire signed [15:0] fm_sound;
wire [7:0] control = ay_a_oe ? ay_a : 8'hff;
reg  [7:0] sample_select;
wire       pcm_armed;
reg [14:0] irq_div;
wire irq = cen6 && irq_div == 15'd24999;
reg [15:0] pcm_index;
reg        pcm_playing;
reg signed [3:0] pcm_sound;
wire [3:0] pcm_nibble = pcm_index[0] ? pcm_data[3:0] : pcm_data[7:4];
wire trigger = pcm_armed && control == 8'hf9;
wire signed [15:0] ay_mix = {{2{ay_ac[10]}}, ay_ac, 3'b000};
wire signed [15:0] pcm_mix = {{3{pcm_sound[3]}}, pcm_sound, 9'd0};

assign rom_addr = a[14:0];
assign rom_cs   = rd && !a[15];
assign ram_addr = a[10:0];
assign ram_din  = cpu_dout;
assign ram_we   = wr && ram_cs && cpu_cen;
assign pcm_addr = pcm_index[15:1];

always @* begin
    cpu_din = 8'hff;
    if (rd) begin
        case (1'b1)
            rom_cs:        cpu_din = rom_data;
            fm_read:       cpu_din = fm_data;
            ram_cs:        cpu_din = ram_data;
            a == 16'hd800: cpu_din = sound_cmd;
            default: ;
        endcase
    end
end

always @(posedge clk) begin
    if (rst) begin
        irq_div       <= 0;
        sound_reply   <= 0;
        sample_select <= 0;
        pcm_index     <= 0;
        pcm_playing   <= 0;
        pcm_cs        <= 0;
        pcm_sound     <= 0;
        snd           <= 0;
    end else begin
        if (cen6) irq_div <= irq ? 15'd0 : irq_div + 15'd1;
        if (wr && cpu_cen && a == 16'hd000) sound_reply <= cpu_dout;
        if (ay_b_oe) sample_select <= ay_b;

        if (trigger && !pcm_cs) begin
            pcm_index   <= {sample_select[3:0], 12'd0};
            pcm_playing <= 1;
            pcm_cs      <= 1;
        end else if (pcm_cs && pcm_ok) begin
            pcm_sound   <= $signed(pcm_nibble ^ 4'h8);
            pcm_index   <= pcm_index + 16'd1;
            pcm_playing <= pcm_index[11:0] != 12'hfff;
            pcm_cs      <= 0;
        end else if (cen_pcm && !pcm_cs) begin
            pcm_cs <= pcm_playing;
            if (!pcm_playing) pcm_sound <= 0;
        end

        if (sample) begin
            snd <= (snd_en[0] ? fm_sound >>> 1 : 16'sd0) +
                   (snd_en[1] ? ay_mix        : 16'sd0) +
                   (snd_en[2] ? pcm_mix       : 16'sd0);
        end
    end
end

jtframe_sh #(
    .W ( 1 ),
    .L ( 1 )
) u_pcm_arm(
    .clk    ( clk                      ),
    .clk_en ( 1'b1                     ),
    .din    ( !rst && control == 8'he9 ),
    .drop   ( pcm_armed                )
);

jtframe_z80_romwait #(
    .CLR_INT ( 1 )
) u_cpu(
    .rst_n   ( ~rst            ),
    .clk     ( clk             ),
    .cen     ( cen_sound & run ),
    .cpu_cen ( cpu_cen         ),
    .int_n   ( ~irq            ),
    .nmi_n   ( 1'b1            ),
    .busrq_n ( 1'b1            ),
    .m1_n    (                 ),
    .mreq_n  ( mreq_n          ),
    .iorq_n  (                 ),
    .rd_n    ( rd_n            ),
    .wr_n    ( wr_n            ),
    .rfsh_n  ( rfsh_n          ),
    .halt_n  (                 ),
    .busak_n (                 ),
    .A       ( a               ),
    .din     ( cpu_din         ),
    .dout    ( cpu_dout        ),
    .rom_cs  ( rom_cs          ),
    .rom_ok  ( rom_ok          )
);

jtopl2 u_fm(
    .rst    ( rst                       ),
    .clk    ( clk                       ),
    .cen    ( cen_sound                 ),
    .din    ( cpu_dout                  ),
    .addr   ( a[0]                      ),
    .cs_n   ( ~(fm_read | fm_port & wr) ),
    .wr_n   ( wr_n                      ),
    .dout   ( fm_data                   ),
    .irq_n  (                           ),
    .snd    ( fm_sound                  ),
    .sample ( sample                    )
);

jt49_bus u_ay(
    .rst_n   ( ~rst             ),
    .clk     ( clk              ),
    .clk_en  ( cen_ay           ),
    .bdir    ( ay_write         ),
    .bc1     ( ay_write & ~a[0] ),
    .din     ( cpu_dout         ),
    .sel     ( 1'b1             ),
    .dout    (                  ),
    .sound   ( ay_sound         ),
    .A       (                  ),
    .B       (                  ),
    .C       (                  ),
    .sample  ( ay_sample        ),
    .IOA_in  ( 8'hff            ),
    .IOA_out ( ay_a             ),
    .IOA_oe  ( ay_a_oe          ),
    .IOB_in  ( 8'hff            ),
    .IOB_out ( ay_b             ),
    .IOB_oe  ( ay_b_oe          )
);

jtframe_dcrm #(
    .SW ( 11 )
) u_ay_dc(
    .rst    ( rst              ),
    .clk    ( clk              ),
    .sample ( ay_sample        ),
    .din    ( {1'b0, ay_sound} ),
    .dout   ( ay_ac            )
);

endmodule
