/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 22-11-2023 */
/* verilator coverage_off */
module jt680x_ctrl #(parameter M6802=0)(
    input        rst,
    input        clk,
    input        cen,
    input [15:0] md,
    output       ni,
    output       halt,
    output       vma,
    output reg   irq_ack,
    // interrupts
    input        i,
    input        irq,
    input        nmi,
    input        irq_icf,
    input        irq_ocf,
    input        irq_tof,
    input        irq_sci,
    input        irq2,      // only 6301
    input        irq_cmf,   // only 6301
    output reg [3:0] iv,
    // bus sharing - 6301
    input        ext_halt,  // active high
    output reg   ba,
    // control
    output       alt,
    output       alu16,
    output       branch,
    output       brlatch,
    output       fetch,
    output       inc_pc,
    output       md_shift,
    output       op0inv,
    output       wr,
    output [1:0] carry_sel,
    output [2:0] ea_sel,
    output [1:0] opnd_sel,
    output [3:0] alu_sel,
    output [3:0] ld_sel,
    output [3:0] rmux_sel,
    output [4:0] cc_sel,
    // info
    output reg   stack_busy
);

localparam USTEP_W = M6802 ? 5 : 4;
localparam AW = USTEP_W + 8;
wire [AW-1:0] uaddr = rom.uaddr;
wire [USTEP_W-1:0] nx_ualo = uaddr[USTEP_W-1:0] + 1'd1;
wire swi, still;
reg  nmi_l, pendng;

wire maskable = irq | irq_icf | irq_ocf | irq_tof | irq_sci | irq2 | irq_cmf;

generate
    if(M6802) begin : rom
        `include "6802_param.vh"
        `include "6802.vh"
        assign vma = !invalid && !ba;
    end else begin : rom
        wire alt, alu16, branch, brlatch, fetch, inc_pc, md_shift;
        wire op0inv, wr, ni, halt, swi;
        wire [1:0] carry_sel, opnd_sel;
        wire [3:0] alu_sel, ld_sel, rmux_sel;
        wire [4:0] cc_sel, jsr_sel;
        wire pc_sel = inc_pc;
        wire shift_sel = md_shift;
        wire [1:0] ea_sel;
        `include "6801_param.vh"
        `include "6801.vh"
        assign vma = fetch || wr;
    end

    if(M6802) begin : wide_ea
        assign ea_sel = rom.ea_sel;
    end else begin : extend_ea
        assign ea_sel = {1'b0,rom.ea_sel};
    end
endgenerate

assign alt       = rom.alt;
assign alu16     = rom.alu16;
assign branch    = rom.branch;
assign brlatch   = rom.brlatch;
assign fetch     = rom.fetch;
assign inc_pc    = rom.pc_sel;
assign md_shift  = rom.shift_sel;
assign op0inv    = rom.op0inv;
assign wr        = rom.wr;
assign ni        = rom.ni;
assign halt      = rom.halt;
assign swi       = rom.swi;
assign carry_sel = rom.carry_sel;
assign opnd_sel  = rom.opnd_sel;
assign alu_sel   = rom.alu_sel;
assign ld_sel    = rom.ld_sel;
assign rmux_sel  = rom.rmux_sel;
assign cc_sel    = rom.cc_sel;

wire [AW-1:0] ivrd_addr = rom.IVRD_SEQA;
wire [AW-1:0] isrv_addr = rom.ISRV_SEQA;

assign still = ni & ext_halt;

// reg [255:0] ops, ops_old;
// integer k;

always @(posedge clk) begin
    if(M6802 && rst) nmi_l <= 0;
    else if(cen) nmi_l <= nmi;
end

always @(posedge clk) begin
    if( rst ) begin
        rom.uaddr      <= ivrd_addr;
        rom.jsr_ret    <= 0;
        iv         <= 4'o17; // reset vector
        ba         <= 0;
        stack_busy <= 1;
        pendng     <= 0;
        irq_ack    <= 0;
    end else if(cen) begin
        irq_ack <= 0;
        if( nmi & ~nmi_l ) pendng <= 1;
        if(!halt && !still) rom.uaddr[USTEP_W-1:0] <= nx_ualo;
        if( swi ) iv <= 4'o15; // lowest priority
        if(  halt | (ni & ext_halt) ) ba<=1;
        if( ~halt & ~ext_halt       ) ba<=0;
        if( ni | halt ) begin
            // A halt instruction is a wait state until an interrupt is
            // actually serviceable. Normal NI boundaries still dispatch the
            // next opcode when no interrupt is pending.
            if( !still && ( !halt || ( ~ext_halt &
                ( pendng | ( ~i & maskable ) |
                    ( uaddr[USTEP_W+7:USTEP_W]==8'h1a & maskable ) ) ) ) ) begin
                rom.uaddr <= { md[7:0], {USTEP_W{1'b0}} };
                stack_busy <= 0;
                // ops[md[7:0]] <= 1;
                // if( ops_old != ops ) begin
                //     $display("---------");
                //     for(k=0;k<16;k=k+1)
                //         $display("%02X: %X",k<<4,ops[(k<<4)+:16]);
                //     ops_old = ops;
                // end
            end
            if( ~i & ~ext_halt ) begin // maskable interrupts by priority
                if(!pendng && maskable) irq_ack <= 1;
                // alt signal used to bypass the register push to the stack (set by WAI instruction)
                if( irq_sci) begin iv <= 4'o10; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end // lowest priority
                if( irq_cmf) begin iv <= 4'o06; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end
                if( irq2   ) begin iv <= 4'o05; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end
                if( irq_tof) begin iv <= 4'o11; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end
                if( irq_ocf) begin iv <= 4'o12; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end
                if( irq_icf) begin iv <= 4'o13; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end
                if( irq    ) begin iv <= 4'o14; rom.uaddr <= alt ? ivrd_addr : isrv_addr; stack_busy<=1; end // highest priority
            end
            if( M6802 && halt && !ext_halt && !i && maskable ) ba <= 0;
            if( pendng && (!M6802 || !ext_halt) ) begin
                if(M6802 && halt) ba <= 0;
                iv <= 4'o16;
                rom.uaddr <= alt ? ivrd_addr : isrv_addr;
                stack_busy <= 1;
                pendng <= 0;
            end
        end
        if( rom.jsr_en ) begin
            rom.jsr_ret <= uaddr;
            rom.jsr_ret[USTEP_W-1:0] <= nx_ualo;
            rom.uaddr   <= rom.jsr_ua;
        end
    end
end

endmodule
