/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_main(
    input         rst, clk, cen, pause_n, lvbl, spcpostn,
    input  [ 7:0] dip_a, dip_b, cabinet, stick1, stick2,
    output [17:0] rom_addr,
    output        rom_cs,
    input  [ 7:0] rom_data,
    input         rom_ok,
    output [15:0] addr,
    output [ 7:0] dout,
    input  [ 7:0] work_q, vram_q, sprite_q, palette_q, palette_ext_q,
    output        work_we, vram_we, sprite_we, palette_we, palette_ext_we,
    output [ 1:0] mailbox_addr,
    output        mailbox_we,
    input  [ 7:0] mailbox_q,
    output reg [ 4:0] bg0_bank, bg1_bank,
    output reg [ 7:0] bg0_scroll, bg1_scroll,
    output reg [ 1:0] text_bank,
    output reg [ 7:0] layer_ctrl
);

wire        mreq_n, iorq_n, rd_n, wr_n, m1_n, rfsh_n, cpu_cen;
wire        mem_cycle = !mreq_n && rfsh_n;
wire        io_cycle  = !iorq_n && m1_n;
wire        write = !wr_n && cpu_cen;
wire        fixed_rom = !addr[15];
wire        bank_rom  = addr[15:14] == 2'b10;
wire        work_cs   = mem_cycle && addr[15:13] == 3'b110;
wire        vram_cs   = mem_cycle && (addr[15:10] == 6'h38 ||
                       addr[15:10] == 6'h39 || addr[15:10] == 6'h3a ||
                       addr[15:8] == 8'hef);
wire        sprite_cs = mem_cycle && addr[15:8] == 8'hec;
wire        palette_cs = mem_cycle && addr[15:8] == 8'hed;
wire        palette_ext_cs = mem_cycle && addr[15:8] == 8'hee;
wire        ppi0_cs = io_cycle && addr[7:2] == 6'h10;
wire        ppi1_cs = io_cycle && addr[7:2] == 6'h20;
wire        mailbox_cs = io_cycle && addr[7:2] == 6'h30;
wire [ 7:0] ppi0_q, ppi1_q, portc;
reg         bank_enabled;
wire [ 3:0] bank = bank_enabled ? portc[3:0] : 4'd0;
wire        bank_present = spcpostn ? bank < 4'd10 : !bank[3];
wire [ 7:0] decrypted;
reg  [ 7:0] din;

assign rom_addr       = fixed_rom ? {3'b0, addr[14:0]} :
                        18'h08000 + {bank, addr[13:0]};
assign rom_cs         = mem_cycle && !rd_n && (fixed_rom || (bank_rom && bank_present));
assign work_we        = work_cs && write;
assign vram_we        = vram_cs && write;
assign sprite_we      = sprite_cs && write;
assign palette_we     = palette_cs && write;
assign palette_ext_we = palette_ext_cs && write;
assign mailbox_addr   = addr[1:0];
assign mailbox_we     = mailbox_cs && write;

always @* begin
    din = 8'hff;
    case (1'b1)
        rom_cs:           din = spcpostn && fixed_rom ? decrypted : rom_data;
        mem_cycle && bank_rom: din = 8'd0;
        work_cs:          din = work_q;
        vram_cs:          din = vram_q;
        sprite_cs:        din = sprite_q;
        palette_cs:       din = palette_q;
        palette_ext_cs:   din = palette_ext_q;
        ppi0_cs:          din = ppi0_q;
        ppi1_cs:          din = ppi1_q;
        mailbox_cs:       din = mailbox_q;
        default:          din = 8'hff;
    endcase
end

always @(posedge clk) begin
    if (rst) begin
        bank_enabled <= 0;
        bg0_bank     <= 0;
        bg1_bank     <= 0;
        text_bank    <= 0;
        bg0_scroll   <= 0;
        bg1_scroll   <= 0;
        layer_ctrl   <= 0;
    end else begin
        if (ppi0_cs && write && addr[1]) bank_enabled <= 1;
        if (mem_cycle && write) begin
            case (addr)
                16'hf000: bg0_bank   <= dout[4:0];
                16'hf001: bg0_scroll <= dout;
                16'hf002: bg1_bank   <= dout[4:0];
                16'hf003: bg1_scroll <= dout;
                16'hf004: text_bank  <= dout[1:0];
                16'hf005: layer_ctrl <= dout;
                default: ;
            endcase
        end
    end
end

jtangelk_3170005 u_decrypt(
    .addr      ( addr[14:0] ),
    .opcode    ( ~m1_n      ),
    .encrypted ( rom_data   ),
    .decrypted ( decrypted  )
);

jtframe_z80_romwait #(
    .CLR_INT ( 1 )
) u_cpu(
    .rst_n   ( ~rst           ),
    .clk     ( clk            ),
    .cen     ( cen && pause_n ),
    .cpu_cen ( cpu_cen        ),
    .int_n   ( lvbl           ),
    .nmi_n   ( 1'b1           ),
    .busrq_n ( 1'b1           ),
    .m1_n    ( m1_n           ),
    .mreq_n  ( mreq_n         ),
    .iorq_n  ( iorq_n         ),
    .rd_n    ( rd_n           ),
    .wr_n    ( wr_n           ),
    .rfsh_n  ( rfsh_n         ),
    .halt_n  (                ),
    .busak_n (                ),
    .A       ( addr           ),
    .din     ( din            ),
    .dout    ( dout           ),
    .rom_cs  ( rom_cs         ),
    .rom_ok  ( rom_ok         )
);

jt8255 u_dips(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .addr       ( addr[1:0] ),
    .din        ( dout      ),
    .dout       ( ppi0_q    ),
    .rdn        ( rd_n      ),
    .wrn        ( wr_n      ),
    .csn        ( ~ppi0_cs  ),
    .porta_din  ( dip_a     ),
    .portb_din  ( dip_b     ),
    .portc_din  ( 8'hff     ),
    .porta_dout (           ),
    .portb_dout (           ),
    .portc_dout ( portc     )
);

jt8255 u_inputs(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .addr       ( addr[1:0] ),
    .din        ( dout      ),
    .dout       ( ppi1_q    ),
    .rdn        ( rd_n      ),
    .wrn        ( wr_n      ),
    .csn        ( ~ppi1_cs  ),
    .porta_din  ( cabinet   ),
    .portb_din  ( stick1    ),
    .portc_din  ( stick2    ),
    .porta_dout (           ),
    .portb_dout (           ),
    .portc_dout (           )
);

endmodule
