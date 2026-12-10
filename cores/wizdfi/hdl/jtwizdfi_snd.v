/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_snd(
    input                   rst,
    input                   clk,
    input                   cen_huc, cen_opm, cen_oki1, cen_oki2,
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
    output          [18:0]  oki1_addr, oki2_addr,
    input           [ 7:0]  oki1_data, oki2_data,
    input                   oki1_ok, oki2_ok,
    output signed   [15:0]  opm_l, opm_r,
    output signed   [13:0]  pcm1, pcm2
);

wire [20:0] addr;
wire [ 7:0] cpu_dout, opm_data, pcm1_data, pcm2_data;
wire [17:0] sample1_addr, sample2_addr;
wire bank1, bank2;
wire sx, ce, rdn, wrn, opm_irqn;
reg huc_gate;
reg active, irq, ready;
reg [7:0] cpu_din, latch;

wire huc_clk = clk & huc_gate;
wire ram_cs = active && addr[20:13] == 8'hf8;
wire opm_cs = active && addr[20:1] == 20'h88000;
wire pcm1_cs = active && addr[20:1] == 20'h90000;
wire pcm2_cs = active && addr[20:1] == 20'h98000;
wire latch_cs = active && addr == 21'h140000;

assign rom_cs   = active && addr[20:16] == 5'd0;
assign rom_addr = addr[15:0];
assign ram_we   = ram_cs && !wrn;
assign ram_addr = addr[12:0];
assign ram_din  = cpu_dout;
assign oki1_addr = {bank1, sample1_addr};
assign oki2_addr = {bank2, sample2_addr};

always @(negedge clk) huc_gate <= rst || cen_huc;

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
        pcm1_cs:        cpu_din <= pcm1_data;
        pcm2_cs:        cpu_din <= pcm2_data;
        latch_cs:       cpu_din <= latch;
        default:        cpu_din <= 8'h00;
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
    .ct1   ( bank1    ),
    .ct2   ( bank2    ),
    .irq_n ( opm_irqn ),
    .left  ( opm_l    ),
    .right ( opm_r    )
);

jt6295 #(
    .INTERPOL ( 0 )
) u_oki1(
    .rst      ( rst             ),
    .clk      ( clk             ),
    .cen      ( cen_oki1        ),
    .ss       ( 1'b1            ),
    .wrn      ( !pcm1_cs || wrn ),
    .din      ( cpu_dout        ),
    .dout     ( pcm1_data       ),
    .rom_addr ( sample1_addr    ),
    .rom_data ( oki1_data       ),
    .rom_ok   ( oki1_ok         ),
    .sound    ( pcm1            ),
    .sample   (                 )
);

jt6295 #(
    .INTERPOL ( 0 )
) u_oki2(
    .rst      ( rst             ),
    .clk      ( clk             ),
    .cen      ( cen_oki2        ),
    .ss       ( 1'b1            ),
    .wrn      ( !pcm2_cs || wrn ),
    .din      ( cpu_dout        ),
    .dout     ( pcm2_data       ),
    .rom_addr ( sample2_addr    ),
    .rom_data ( oki2_data       ),
    .rom_ok   ( oki2_ok         ),
    .sound    ( pcm2            ),
    .sample   (                 )
);

endmodule
