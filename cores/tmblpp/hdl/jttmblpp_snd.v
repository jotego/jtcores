/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_snd(
    input                   rst,
    input                   clk,
    input                   cen_opm,
    input                   cen_oki,
    input                   latch_we,
    input           [ 7:0]  latch_data,
    output                  rom_cs,
    output          [15:0]  rom_addr,
    input           [ 7:0]  rom_data,
    input                   rom_ok,
    output                  ram_we,
    output          [12:0]  ram_addr,
    output          [ 7:0]  ram_din,
    input           [ 7:0]  ram_data,
    output          [16:0]  oki_addr,
    input           [ 7:0]  oki_data,
    input                   oki_ok,
    output signed   [15:0]  opm_l, opm_r,
    output signed   [13:0]  pcm
);

wire [20:0] addr;
wire [ 7:0] cpu_dout, opm_data, pcm_data;
wire [17:0] sample_addr;
wire sx, ce, rdn, wrn, opm_irqn;
wire [1:0] huc_cen;
reg huc_gate;
reg active, irq, ready;
reg [7:0] cpu_din, latch;

wire huc_clk = clk & huc_gate;
wire ram_cs = active && addr[20:13] == 8'hf8;
wire unpopulated_cs = active && (addr[20:1] == 20'h80000 || addr[20:1] == 20'h98000);
wire opm_cs = active && addr[20:1] == 20'h88000;
wire pcm_cs = active && addr[20:1] == 20'h90000;
wire latch_cs = active && addr[20:1] == 20'ha0000;

assign rom_cs   = active && addr[20:16] == 5'd0;
assign rom_addr = addr[15:0];
assign ram_we   = ram_cs && !wrn;
assign ram_addr = addr[12:0];
assign ram_din  = cpu_dout;
assign oki_addr = sample_addr[16:0];

jtframe_frac_cen #(
    .WC ( 13 )
) u_cen(
    .rst  ( rst      ),
    .clk  ( clk      ),
    .n    ( 13'd4833 ),
    .m    ( 13'd5600 ),
    .cen  ( huc_cen  ),
    .cenb (          )
);

always @(negedge clk) huc_gate <= rst || huc_cen[0];

always @(posedge clk) begin
    if (rst) begin
        active <= 0;
        irq    <= 0;
        ready  <= 0;
        latch  <= 0;
    end else begin
        if (sx)      active <= 1;
        else if (ce) active <= 0;

        if (latch_we) begin
            latch <= latch_data;
            irq   <= 1;
        end else if (latch_cs && !rdn) begin
            irq <= 0;
        end
        ready <= !rom_cs || rom_ok;
    end

    case (1'b1)
        ram_cs:         cpu_din <= ram_data;
        rom_cs:         cpu_din <= rom_data;
        opm_cs:         cpu_din <= opm_data;
        pcm_cs:         cpu_din <= pcm_data;
        latch_cs:       cpu_din <= latch;
        unpopulated_cs: cpu_din <= 8'h00;
        default:        cpu_din <= 8'hff;
    endcase
end

HUC6280 u_cpu(
    .CLK       ( huc_clk  ),
    .RST_N     ( !rst     ),
    .WAIT_N    ( ready    ),
    .SX        ( sx       ),
    .A         ( addr     ),
    .DI        ( cpu_din  ),
    .DO        ( cpu_dout ),
    .WR_N      ( wrn      ),
    .RD_N      ( rdn      ),
    .RDY       ( 1'b1     ),
    .NMI_N     ( 1'b1     ),
    .IRQ1_N    ( !irq     ),
    .IRQ2_N    ( opm_irqn ),
    .CE        ( ce       ),
    .CEK_N     (          ),
    .CE7_N     (          ),
    .CER_N     (          ),
    .PRE_RD    (          ),
    .PRE_WR    (          ),
    .HSM       (          ),
    .O         (          ),
    .K         ( 8'd0     ),
    .VDCNUM    ( 1'b0     ),
    .AUD_LDATA (          ),
    .AUD_RDATA (          )
);

jtikaopm u_opm(
    .rst   ( rst      ),
    .clk   ( clk      ),
    .cen   ( cen_opm  ),
    .cs_n  ( !opm_cs  ),
    .rd_n  ( rdn      ),
    .wr_n  ( wrn      ),
    .a0    ( addr[0]  ),
    .din   ( cpu_dout ),
    .dout  ( opm_data ),
    .ct1   (          ),
    .ct2   (          ),
    .irq_n ( opm_irqn ),
    .left  ( opm_l    ),
    .right ( opm_r    )
);

jt6295 #(
    .INTERPOL ( 0 )
) u_oki(
    .rst      ( rst            ),
    .clk      ( clk            ),
    .cen      ( cen_oki        ),
    .ss       ( 1'b1           ),
    .wrn      ( !pcm_cs || wrn ),
    .din      ( cpu_dout       ),
    .dout     ( pcm_data       ),
    .rom_addr ( sample_addr    ),
    .rom_data ( oki_data       ),
    .rom_ok   ( oki_ok         ),
    .sound    ( pcm            ),
    .sample   (                )
);

endmodule
