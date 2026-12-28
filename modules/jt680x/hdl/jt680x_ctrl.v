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
reg  [AW-1:0] uaddr, jsr_ret, next_addr;
wire [AW-1:0] rom_addr = uaddr;
wire [AW-1:0] ret_addr = jsr_ret;
wire [AW-1:0] rom_target, ivrd_addr, isrv_addr;
wire [USTEP_W-1:0] nx_ualo = uaddr[USTEP_W-1:0] + 1'd1;
wire rom_jump, swi, still;
wire [ 2:0] rom_ea;
wire [11:0] flags;
wire [20:0] selectors;
reg  nmi_l, pendng;

wire maskable = irq | irq_icf | irq_ocf | irq_tof | irq_sci | irq2 | irq_cmf;

generate
    if(M6802) begin : gen_6802
        `include "6802_param.vh"
        `include "6802_dec.vh"
        `include "6802.vh"

        reg [UCODE_DW-1:0] rom[0:UCODE_WORDS-1];
        reg [UCODE_DW-1:0] word;

        initial $readmemb("6802.uc",rom);
        // Sample the next address so the ROM and uaddr advance on the same edge.
        always @(posedge clk) if(rst || cen) word <= rom[next_addr];
        always @* jsr_ret = ret_addr;

        assign ucode_data = word;
        assign rom_jump   = jsr_en;
        assign rom_target = jsr_ua;
        assign ivrd_addr  = IVRD_SEQA;
        assign isrv_addr  = ISRV_SEQA;
        assign rom_ea     = ea_sel;
        assign vma        = !invalid && !ba;
        assign flags      = {alt,alu16,branch,brlatch,fetch,pc_sel,shift_sel,op0inv,wr,ni,halt,swi};
        assign selectors  = {carry_sel,opnd_sel,alu_sel,ld_sel,rmux_sel,cc_sel};
    end else begin : gen_6801
        wire [4:0] jsr_sel;
        wire [1:0] ea_sel;
        `include "6801_param.vh"
        `include "6801.vh"

        always @* begin
            uaddr   = rom_addr;
            jsr_ret = ret_addr;
        end
        assign rom_jump   = jsr_en;
        assign rom_target = jsr_ua;
        assign ivrd_addr  = IVRD_SEQA;
        assign isrv_addr  = ISRV_SEQA;
        assign rom_ea     = {1'b0,ea_sel};
        assign vma        = fetch || wr;
    end
    if(M6802) begin : decode
        assign {alt,alu16,branch,brlatch,fetch,inc_pc,md_shift,op0inv,wr,ni,halt,swi} = flags;
        assign {carry_sel,opnd_sel,alu_sel,ld_sel,rmux_sel,cc_sel} = selectors;
    end
endgenerate

assign ea_sel = rom_ea;
assign still = ni & ext_halt;

wire [AW-1:0] step_addr = {uaddr[AW-1:USTEP_W],nx_ualo};
wire take_irq = ~i & ~ext_halt & maskable;
wire take_nmi = pendng && (!M6802 || !ext_halt);
wire wake = pendng || (!i && maskable) || (uaddr[AW-1:USTEP_W]==8'h1a && maskable);
wire dispatch = !still && (!halt || (!ext_halt && wake));

always @* begin
    next_addr = halt || still ? uaddr : step_addr;
    if(ni || halt) begin
        if(dispatch) next_addr = {md[7:0],{USTEP_W{1'b0}}};
        // WAI has already pushed the interrupt frame.
        if(take_irq || take_nmi) next_addr = alt ? ivrd_addr : isrv_addr;
    end
    if(rom_jump) next_addr = rom_target;
    if(rst) next_addr = ivrd_addr;
end

always @(posedge clk) if(rst || cen) uaddr <= next_addr;

// reg [255:0] ops, ops_old;
// integer k;

always @(posedge clk) begin
    if(M6802 && rst) nmi_l <= 0;
    else if(cen) nmi_l <= nmi;
end

always @(posedge clk) begin
    if( rst ) begin
        jsr_ret    <= 0;
        iv         <= 4'o17; // reset vector
        ba         <= 0;
        stack_busy <= 1;
        pendng     <= 0;
        irq_ack    <= 0;
    end else if(cen) begin
        irq_ack <= 0;
        if( nmi & ~nmi_l ) pendng <= 1;
        if( swi ) iv <= 4'o15; // lowest priority
        if(  halt | (ni & ext_halt) ) ba<=1;
        if( ~halt & ~ext_halt       ) ba<=0;
        if( ni | halt ) begin
            // A halt instruction is a wait state until an interrupt is
            // actually serviceable. Normal NI boundaries still dispatch the
            // next opcode when no interrupt is pending.
            if( dispatch ) begin
                stack_busy <= 0;
                // ops[md[7:0]] <= 1;
                // if( ops_old != ops ) begin
                //     $display("---------");
                //     for(k=0;k<16;k=k+1)
                //         $display("%02X: %X",k<<4,ops[(k<<4)+:16]);
                //     ops_old = ops;
                // end
            end
            if( take_irq ) begin // maskable interrupts by priority
                if(!pendng) irq_ack <= 1;
                stack_busy <= 1;
                if( irq_sci) iv <= 4'o10; // lowest priority
                if( irq_cmf) iv <= 4'o06;
                if( irq2   ) iv <= 4'o05;
                if( irq_tof) iv <= 4'o11;
                if( irq_ocf) iv <= 4'o12;
                if( irq_icf) iv <= 4'o13;
                if( irq    ) iv <= 4'o14; // highest priority
            end
            if( M6802 && halt && !ext_halt && !i && maskable ) ba <= 0;
            if( take_nmi ) begin
                if(M6802 && halt) ba <= 0;
                iv <= 4'o16;
                stack_busy <= 1;
                pendng <= 0;
            end
        end
        if( rom_jump ) jsr_ret <= step_addr;
    end
end

endmodule
