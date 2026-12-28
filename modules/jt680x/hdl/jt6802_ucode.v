/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-12-2026 */

module jt6802_ucode(
    input  [12:0] addr,
    input  [12:0] ret_addr,
    output        jump,
    output [12:0] jump_addr,
    output [12:0] reset_addr,
    output [12:0] irq_addr,
    output [12:0] flags,
    output [23:0] selectors
);

`include "6802_param.vh"
`include "6802.vh"

always @* begin
    uaddr   = addr;
    jsr_ret = ret_addr;
end

assign jump       = jsr_en;
assign jump_addr  = jsr_ua;
assign reset_addr = IVRD_SEQA;
assign irq_addr   = ISRV_SEQA;
assign flags      = {alt,alu16,branch,brlatch,fetch,pc_sel,shift_sel,op0inv,wr,ni,halt,swi,invalid};
assign selectors  = {carry_sel,ea_sel,opnd_sel,alu_sel,ld_sel,rmux_sel,cc_sel};

endmodule
