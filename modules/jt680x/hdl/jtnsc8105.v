/* SPDX-FileCopyrightText: 2026 JOTEGO
 * SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 29-12-2026 */

module jtnsc8105(
    input             m6802,
    input             rst,
    input             cpu_rst,
    input             clk,
    input             cen,
    input             enable,
    input             ready,
    input             mr_n,
    input      [ 7:0] din,
    output     [15:0] addr,
    output     [ 7:0] dout,
    output            e,
    output            vma,
    output            wr,
    output            done,
    output            instruction_end,
    output            opcode_fetch,
    input             ext_halt,
    output            ba,
    input             irq,
    input             nmi
);

wire [7:0] opcode_raw;
wire [7:0] opcode = m6802 ? opcode_raw :
    {opcode_raw[6],opcode_raw[7],opcode_raw[5:2],opcode_raw[0],opcode_raw[1]};

jt6802 #(
    .EXT_DECODE ( 1 )
) u_6802(
    .rst             ( rst             ),
    .cpu_rst         ( cpu_rst         ),
    .clk             ( clk             ),
    .cen             ( cen             ),
    .enable          ( enable          ),
    .ready           ( ready           ),
    .mr_n            ( mr_n            ),
    .din             ( din             ),
    .opcode          ( opcode          ),
    .opcode_raw      ( opcode_raw      ),
    .addr            ( addr            ),
    .dout            ( dout            ),
    .e               ( e               ),
    .vma             ( vma             ),
    .wr              ( wr              ),
    .done            ( done            ),
    .instruction_end ( instruction_end ),
    .opcode_fetch    ( opcode_fetch    ),
    .ext_halt        ( ext_halt        ),
    .ba              ( ba              ),
    .irq             ( irq             ),
    .nmi             ( nmi             )
);

endmodule
