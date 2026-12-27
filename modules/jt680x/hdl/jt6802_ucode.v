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
    output        o_alt,
    output        o_alu16,
    output        o_branch,
    output        o_brlatch,
    output        o_fetch,
    output        o_inc_pc,
    output        o_md_shift,
    output        o_op0inv,
    output        o_wr,
    output        o_ni,
    output        o_halt,
    output        o_swi,
    output        o_invalid,
    output [ 1:0] o_carry_sel,
    output [ 2:0] o_ea_sel,
    output [ 1:0] o_opnd_sel,
    output [ 3:0] o_alu_sel,
    output [ 3:0] o_ld_sel,
    output [ 3:0] o_rmux_sel,
    output [ 4:0] o_cc_sel
);

`include "6802_param.vh"
`include "6802.vh"

always @* begin
    uaddr   = addr;
    jsr_ret = ret_addr;
end

assign jump         = jsr_en;
assign jump_addr    = jsr_ua;
assign reset_addr   = IVRD_SEQA;
assign irq_addr     = ISRV_SEQA;
assign o_alt        = alt;
assign o_alu16      = alu16;
assign o_branch     = branch;
assign o_brlatch    = brlatch;
assign o_fetch      = fetch;
assign o_inc_pc     = pc_sel;
assign o_md_shift   = shift_sel;
assign o_op0inv     = op0inv;
assign o_wr         = wr;
assign o_ni         = ni;
assign o_halt       = halt;
assign o_swi        = swi;
assign o_invalid    = invalid;
assign o_carry_sel  = carry_sel;
assign o_ea_sel     = ea_sel;
assign o_opnd_sel   = opnd_sel;
assign o_alu_sel    = alu_sel;
assign o_ld_sel     = ld_sel;
assign o_rmux_sel   = rmux_sel;
assign o_cc_sel     = cc_sel;

endmodule
