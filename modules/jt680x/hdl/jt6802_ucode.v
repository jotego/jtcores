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
    output        ctl_alt,
    output        ctl_alu16,
    output        ctl_branch,
    output        ctl_brlatch,
    output        ctl_fetch,
    output        ctl_inc_pc,
    output        ctl_md_shift,
    output        ctl_op0inv,
    output        ctl_wr,
    output        ctl_ni,
    output        ctl_halt,
    output        ctl_swi,
    output        ctl_invalid,
    output        ctl_cpx,
    output        ctl_ea_prev,
    output        ctl_ea_page,
    output        ctl_ea_x,
    output [1:0]  ctl_carry_sel,
    output [2:0]  ctl_ea_sel,
    output [1:0]  ctl_opnd_sel,
    output [3:0]  ctl_alu_sel,
    output [3:0]  ctl_ld_sel,
    output [3:0]  ctl_rmux_sel,
    output [4:0]  ctl_cc_sel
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
assign ctl_alt       = alt;
assign ctl_alu16     = alu16;
assign ctl_branch    = branch;
assign ctl_brlatch   = brlatch;
assign ctl_fetch     = fetch;
assign ctl_inc_pc    = pc_sel;
assign ctl_md_shift  = shift_sel;
assign ctl_op0inv    = op0inv;
assign ctl_wr        = wr;
assign ctl_ni        = ni;
assign ctl_halt      = halt;
assign ctl_swi       = swi;
assign ctl_invalid   = invalid;
assign ctl_cpx       = alu_sel == CPX_ALU;
assign ctl_ea_prev   = ea_sel == O_EA;
assign ctl_ea_page   = ea_sel == P_EA;
assign ctl_ea_x      = ea_sel == X_EA;
assign ctl_carry_sel = carry_sel;
assign ctl_ea_sel    = ea_sel;
assign ctl_opnd_sel  = opnd_sel;
assign ctl_alu_sel   = alu_sel;
assign ctl_ld_sel    = ld_sel;
assign ctl_rmux_sel  = rmux_sel;
assign ctl_cc_sel    = cc_sel;

`define JT680X_COMMON_SELECTORS { \
    ADD_ALU, AND_ALU, ASR_ALU, DAA_ALU, EOR_ALU, LSL_ALU, LSR_ALU, MUL_ALU, OR_ALU, SUB_ALU, \
    CIN_CARRY, SHL_CARRY, SHR_CARRY, LD0_OPND, LD1_OPND, \
    A_LD, B_LD, CC_LD, D_LD, EA_LD, MD_LD, PC_LD, S_LD, X_LD, \
    A_RMUX, B_RMUX, CC_RMUX, D_RMUX, EA_RMUX, IV_RMUX, MD_RMUX, ONE_RMUX, PC_RMUX, S_RMUX, X_RMUX, ZERO_RMUX, \
    C_CC, C0_CC, C1_CC, HNZVC_CC, I0_CC, I1_CC, N0Z1V0C0_CC, N0ZVC_CC, \
    NZV_CC, NZV0_CC, NZV0C0_CC, NZV0C1_CC, NZVC_CC, V0_CC, V1_CC, Z_CC }

localparam MC6802_SELECTORS = {`JT680X_COMMON_SELECTORS,M_EA,S_EA};

generate
    if(1) begin : check_6801
        `include "6801_param.vh"
        if(MC6802_SELECTORS != {`JT680X_COMMON_SELECTORS,1'b0,M_EA,1'b0,S_EA}) begin : mismatch
            jt680x_incompatible_selector_encodings u_error();
        end
    end
endgenerate
`undef JT680X_COMMON_SELECTORS

endmodule
