/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Fujitsu MB8841/MB8842/MB8843/MB8844 4-bit MCU
//
// Clock enable: one instruction cycle (machine cycle) lasts six oscillator
// clocks. With the default CEN_DIV=6, cen runs at the oscillator frequency:
// the clock on the EX pin of the PCB, or half of it if the chip has the
// divide-by-two prescaler mask option. With CEN_DIV=1, cen runs at one sixth
// of that, one pulse per machine cycle, and irq_n, tc_n and sc_n are only
// sampled once per machine cycle. Example: the Namco 5xXX customs of Pole
// Position get 2H = 1.536 MHz on EX and have no prescaler. Use cen at
// 1.536 MHz with CEN_DIV=6, or at 256 kHz with CEN_DIV=1. A machine cycle
// lasts 3.9 us in both cases.
//
// The registers, the RAM and the ports change on the cen that ends a machine
// cycle (mc). Instructions take one or two machine cycles. rom_addr changes on
// one mc and rom_data is read on the next one, which allows one clock of ROM
// latency only if two mc never come on consecutive clk cycles. With CEN_DIV>1
// that always holds. With CEN_DIV=1, cen must stay low for at least one clk
// cycle between pulses. A simulation assertion checks it.
//
// Ports are given as pin-level buses. Wrappers for the 28-pin MB8842/44 set
// PINS=28, leave P, SI, SO and SC unused, use R0-R10 only and connect the R9
// and R10 pins to tc_n and irq_n as well. See README.md
//
// Simulation assertions stop the simulation on uses that the module does not
// model: the mask options below, the TO output, both serial clocks or timer
// and counter at once, and the shared pins of the 28-pin parts. The SC output
// in internal shift clock mode is not modelled either; it gives a warning.

module jtmb88 #(parameter
    ROMW           = 10,    // 10 for MB8843/44 (1kB), 11 for MB8841/42 (2kB)
    RAMW           = 6,     // 6 for MB8843/44 (64 nibbles), 7 for MB8841/42 (128 nibbles)
    /* verilator lint_off UNUSEDPARAM */
    PINS           = 42,    // 42 for MB8841/43, 28 for MB8842/44. Only used by the assertions
    CEN_DIV        = 6,     // cen pulses per machine cycle: 6 (cen = oscillator) or 1
    TIMER_PRESCALE = 32,    // machine cycles per internal timer count. Not in the data sheet
    IRQ_CYCLES     = 3,     // machine cycles taken by the interrupt entry. Not in the data sheet
    // mask options that are not modelled. Simulation stops if they are not 0
    PLA            = 0,     // 1: OUTO goes through the 8-bit output PLA
    SO_LATCH       = 0      // 1: SO output latch
    /* verilator lint_on UNUSEDPARAM */
)(
    input                 rst,
    input                 clk,
    input                 cen,
    // program ROM
    output     [ROMW-1:0] rom_addr,
    input      [     7:0] rom_data,
    // ports
    input      [     3:0] k_in,
    output reg [     7:0] o_out,
    output reg [     3:0] p_out,
    input      [    15:0] r_in,     // pin levels. Bit n is pin Rn
    output reg [    15:0] r_out,    // output latches
    output reg            o_we,     // one-clk strobes, high when the port is written
    output reg            p_we,
    output reg [     3:0] r_we,     // one bit per 4-bit R port
    // control port
    input                 irq_n,
    input                 tc_n,
    input                 sc_n,     // external shift clock
    input                 si,
    output                so
);

localparam PHW = CEN_DIV>1 ? $clog2(CEN_DIV) : 1;
localparam PSW = $clog2(TIMER_PRESCALE+1);
/* verilator lint_off WIDTHTRUNC */
localparam [PHW-1:0] PH_LAST = CEN_DIV-1;
localparam [PSW-1:0] TP_LAST = TIMER_PRESCALE-1;
localparam [    2:0] IRQ_LEN = IRQ_CYCLES;
/* verilator lint_on WIDTHTRUNC */

// registers
reg  [10:0] pc;                 // {PA,PC}. Address of the next ROM byte
reg  [ 3:0] a, x, y, sb, th, tl;
reg  [ 1:0] si_ptr;
reg  [13:0] stack[0:3];         // {CF,ZF,ST,address}
reg  [ 3:0] ram[0:2**RAMW-1];
reg  [ 7:0] pio;                // resources enabled by EN/DIS
reg         st, zf, cf, vf, sf, in_irq;
reg  [ 2:0] pend;               // pending interrupt causes

// sequencing
reg  [PHW-1:0] ph;
reg  [ 7:0] op_l;
reg         ph2;                // second byte of a two-byte instruction
reg  [ 2:0] irq_cnt;
reg  [ 2:0] sb_cnt;
reg  [PSW-1:0] tpre;
reg         irq_l, tc_l, sc_l;

// next state of the instruction execution
reg  [10:0] nx_pc;
reg  [ 3:0] nx_a, nx_x, nx_y, nx_sb, nx_m;
reg  [ 7:0] nx_pio;
reg         nx_st, nx_zf, nx_cf;
reg         m_we, sb_we, t_hwe, t_lwe, push, pop, vf_clr, sf_clr, irq_ret;
reg         wr_o, wr_p, wr_r, set_r, rst_r;
reg  [ 3:0] r_bit;              // R line affected by SETR/RSTR/SETD/RSTD
reg  [ 4:0] alu;

wire [RAMW-1:0] ea, m_addr;
wire [ 1:0] sp_irq;
wire [ 7:0] ir;
wire [ 3:0] m, rport, imm4;
wire [ 1:0] bp;
wire [ 7:0] tval;
wire [ 8:0] tsum;
wire [10:0] pc1, tos;
wire [ 2:0] pend_all, take_set;
wire [ 1:0] t_inc;
wire        mc, two_byte, exec, idle, take, ser_on, ser_tick, ser_full,
            ext_ev, tmr_ev, ser_ev, tc_fall, sc_fall, tpre_hit, t_hwr, t_lwr;

assign mc       = cen && (CEN_DIV==1 || ph==PH_LAST);
assign ir       = ph2 ? op_l : rom_data;
assign imm4     = ir[3:0];
assign bp       = ir[1:0];
assign two_byte = ir[7:1]==7'b0011_111 || ir==8'h3d || ir[7:4]==4'h6;
assign idle     = irq_cnt!=0;
assign exec     = mc && !idle && (ph2 || !two_byte);
assign ea       = {x[RAMW-5:0], y};
assign m_addr   = ir[7:3]==5'b0101_0 ? {{RAMW-3{1'b0}}, ir[2:0]} : ea; // XD and XYD use page 0
assign m        = ram[m_addr];
assign rport    = y[1:0]==0 ? r_in[3:0] : y[1:0]==1 ? r_in[7:4] :
                  y[1:0]==2 ? r_in[11:8] : r_in[15:12];
assign pc1      = pc+11'd1;
assign tos      = stack[si_ptr-2'd1][10:0];
assign rom_addr = pc[ROMW-1:0];
assign so       = sb[0];

// timer/counter
assign tc_fall  = tc_l && !tc_n && pio[6];
assign tpre_hit = mc && pio[7] && tpre==TP_LAST;
assign t_inc    = {1'b0,tc_fall} + {1'b0,tpre_hit};
assign t_hwr    = exec && t_hwe;
assign t_lwr    = exec && t_lwe;
assign tval     = { t_hwr ? a : th, t_lwr ? a : tl };
assign tsum     = {1'b0,tval} + {7'd0,t_inc};
assign tmr_ev   = tsum[8];

// serial port
assign sc_fall  = sc_l && !sc_n;
assign ser_tick = pio[5] ? mc : pio[4] ? sc_fall : 1'b0;
assign ser_on   = ser_tick && !sf;
assign ser_full = sb_cnt==3;
assign ser_ev   = ser_on && ser_full;

// interrupts. Priority: external, timer, serial
assign ext_ev   = irq_l && !irq_n && pio[2];
assign pend_all = pend | {ext_ev, tmr_ev, ser_ev};
assign take_set = pend_all & nx_pio[2:0];
assign take     = exec && !(in_irq && !irq_ret) && take_set!=0;
assign sp_irq   = si_ptr + {1'b0,push} - {1'b0,pop}; // stack slot used by the interrupt

always @* begin
    nx_pc   = pc1;
    nx_a    = a;
    nx_x    = x;
    nx_y    = y;
    nx_sb   = sb;
    nx_m    = a;
    nx_pio  = pio;
    nx_st   = 1;
    nx_zf   = zf;
    nx_cf   = cf;
    m_we    = 0;
    sb_we   = 0;
    t_hwe   = 0;
    t_lwe   = 0;
    push    = 0;
    pop     = 0;
    vf_clr  = 0;
    sf_clr  = 0;
    irq_ret = 0;
    wr_o    = 0;
    wr_p    = 0;
    wr_r    = 0;
    set_r   = 0;
    rst_r   = 0;
    r_bit   = y;
    alu     = 0;
    casez( ir )
        8'h00: ;                                        // NOP
        8'h01: wr_o = 1;                                // OUTO
        8'h02: wr_p = 1;                                // OUTP
        8'h03: wr_r = 1;                                // OUT
        8'h04: nx_y = a;                                // TAY
        8'h05: t_hwe = 1;                               // TATH
        8'h06: t_lwe = 1;                               // TATL
        8'h07: begin nx_sb = a; sb_we = 1; end          // TAS
        8'h08, 8'h0a, 8'h18, 8'h1a: begin               // ICY, STIC, DCY, STDC
            alu   = ir[4] ? {1'b0,y}-5'd1 : {1'b0,y}+5'd1;
            nx_y  = alu[3:0];
            nx_st = ~alu[4];
            if( ir[1] ) m_we = 1;
            if( ir!=8'h18 ) nx_zf = alu[3:0]==0;        // DCY does not change ZF
        end
        8'h09, 8'h19: begin                             // ICM, DCM
            alu   = ir[4] ? {1'b0,m}-5'd1 : {1'b0,m}+5'd1;
            nx_m  = alu[3:0];
            m_we  = 1;
            nx_st = ~alu[4];
            nx_zf = alu[3:0]==0;
        end
        8'h0b: begin                                    // X
            nx_a  = m;
            m_we  = 1;
            nx_zf = m==0;
        end
        8'h0c: begin                                    // ROL
            alu   = {a,cf};
            nx_a  = alu[3:0];
            nx_cf = alu[4];
            nx_st = ~alu[4];
            nx_zf = alu[3:0]==0;
        end
        8'h0d: begin                                    // L
            nx_a  = m;
            nx_zf = m==0;
        end
        8'h0e, 8'h1e: begin                             // ADC, SBC
            alu   = ir[4] ? {1'b0,m}-{1'b0,a}-{4'd0,cf} : {1'b0,m}+{1'b0,a}+{4'd0,cf};
            nx_a  = alu[3:0];
            nx_cf = alu[4];
            nx_st = ~alu[4];
            nx_zf = alu[3:0]==0;
        end
        8'h0f, 8'h1f, 8'h2f: begin                      // AND, OR, EOR
            alu[3:0] = ir[5] ? a^m : ir[4] ? a|m : a&m;
            nx_a  = alu[3:0];
            nx_zf = alu[3:0]==0;
            nx_st = alu[3:0]!=0;
        end
        8'h10, 8'h11: begin                             // DAA, DAS
            alu   = {1'b0,a} + ((cf || a>9) ? (ir[0] ? 5'd10 : 5'd6) : 5'd0);
            nx_a  = alu[3:0];
            nx_cf = alu[4];
            nx_st = ~alu[4];
        end
        8'h12: begin                                    // INK
            nx_a  = k_in;
            nx_zf = k_in==0;
        end
        8'h13: begin                                    // IN
            nx_a  = rport;
            nx_zf = rport==0;
        end
        8'h14, 8'h15, 8'h16, 8'h17: begin               // TYA, TTHA, TTLA, TSA
            nx_a  = ir[1:0]==0 ? y : ir[1:0]==1 ? th : ir[1:0]==2 ? tl : sb;
            nx_zf = nx_a==0;
        end
        8'h1b: begin                                    // XX
            nx_a  = x;
            nx_x  = a;
            nx_zf = x==0;
        end
        8'h1c: begin                                    // ROR
            nx_a  = {cf,a[3:1]};
            nx_cf = a[0];
            nx_st = ~a[0];
            nx_zf = {cf,a[3:1]}==0;
        end
        8'h1d: m_we = 1;                                // ST
        8'h20: set_r = 1;                               // SETR
        8'h21: nx_cf = 1;                               // SETC
        8'h22: rst_r = 1;                               // RSTR
        8'h23: nx_cf = 0;                               // RSTC
        8'h24: nx_st = ~r_in[y];                        // TSTR
        8'h25: nx_st = irq_n;                           // TSTI. IF is the inverted pin
        8'h26: begin nx_st = ~vf; vf_clr = 1; end       // TSTV
        8'h27: begin nx_st = ~sf; sf_clr = 1; end       // TSTS
        8'h28: nx_st = ~cf;                             // TSTC
        8'h29: nx_st = ~zf;                             // TSTZ
        8'h2a: begin                                    // STS
            nx_m  = sb;
            m_we  = 1;
            nx_zf = sb==0;
        end
        8'h2b: begin                                    // LS
            nx_sb = m;
            sb_we = 1;
            nx_zf = m==0;
        end
        8'h2c: begin                                    // RTS
            nx_pc = tos;
            pop   = 1;
        end
        8'h2d: begin                                    // NEG
            nx_a  = -a;
            nx_st = a!=0;
        end
        8'h2e, 8'b1010_????, 8'b1011_????: begin        // C, CYI, CI
            alu   = ir[7] ? {1'b0,imm4}-{1'b0, ir[4] ? a : y} : {1'b0,m}-{1'b0,a};
            nx_cf = alu[4];
            nx_zf = alu[3:0]==0;
            nx_st = alu[3:0]!=0;
        end
        8'b0011_00??: begin                             // SBIT
            nx_m     = m;
            nx_m[bp] = 1;
            m_we     = 1;
        end
        8'b0011_01??: begin                             // RBIT
            nx_m     = m;
            nx_m[bp] = 0;
            m_we     = 1;
        end
        8'b0011_10??: nx_st = ~m[bp];                   // TBIT
        8'h3c: begin                                    // RTI
            nx_pc   = tos;
            pop     = 1;
            irq_ret = 1;
            nx_st   = stack[si_ptr-2'd1][11];
            nx_zf   = stack[si_ptr-2'd1][12];
            nx_cf   = stack[si_ptr-2'd1][13];
        end
        8'h3d: nx_pc = {rom_data[4:0], a, 2'd0};        // JPA
        8'h3e: nx_pio = pio |  rom_data;                // EN
        8'h3f: nx_pio = pio & ~rom_data;                // DIS
        8'b0100_0???: begin                             // SETD, RSTD
            r_bit = {2'd0, bp};
            set_r = ~ir[2];
            rst_r =  ir[2];
        end
        8'b0100_10??: nx_st = ~r_in[{2'b10,bp}];        // TSTD
        8'b0100_11??: nx_st = ~a[bp];                   // TBA
        8'b0101_00??: begin                             // XD
            nx_a  = m;
            m_we  = 1;
            nx_zf = m==0;
        end
        8'b0101_01??: begin                             // XYD
            nx_y  = m;
            nx_m  = y;
            m_we  = 1;
            nx_zf = m==0;
        end
        8'b0101_1???: begin                             // LXI
            nx_x  = {1'b0,ir[2:0]};
            nx_zf = ir[2:0]==0;
        end
        8'b0110_????: begin                             // CALL, JPL
            if( st ) begin
                nx_pc = {ir[2:0], rom_data};
                push  = ~ir[3];
            end
        end
        8'b0111_????: begin                             // AI
            alu   = {1'b0,a}+{1'b0,imm4};
            nx_a  = alu[3:0];
            nx_cf = alu[4];
            nx_st = ~alu[4];
            nx_zf = alu[3:0]==0;
        end
        8'b1000_????: begin                             // LYI
            nx_y  = imm4;
            nx_zf = imm4==0;
        end
        8'b1001_????: begin                             // LI
            nx_a  = imm4;
            nx_zf = imm4==0;
        end
        8'b11??_????: if( st ) nx_pc = {pc1[10:6], ir[5:0]}; // JMP
        default:;
    endcase
end

always @(posedge clk) begin
    if( rst ) begin
        ph      <= 0;
        irq_l   <= 1;
        tc_l    <= 1;
        sc_l    <= 1;
    end else if( cen ) begin
        ph      <= mc ? {PHW{1'b0}} : ph+1'd1;
        irq_l   <= irq_n;
        tc_l    <= tc_n;
        sc_l    <= sc_n;
    end
end

always @(posedge clk) begin
    if( exec && m_we ) ram[m_addr] <= nx_m;
end

// CALL saves the return address. The interrupt saves the address of the next
// instruction and the flags, in the slot after a CALL executed at the same time
always @(posedge clk) if( exec ) begin
    if( push ) stack[si_ptr] <= {3'd0, pc1};
    if( take ) stack[sp_irq] <= {nx_cf, nx_zf, nx_st, nx_pc};
end

always @(posedge clk) begin
    o_we <= exec && wr_o;
    p_we <= exec && wr_p;
    r_we <= 0;
    if( exec && wr_r            ) r_we[y[1:0]]      <= 1;
    if( exec && (set_r | rst_r) ) r_we[r_bit[3:2]] <= 1;
end

always @(posedge clk) begin
    if( rst ) begin
        pc      <= 0;
        a       <= 0;
        x       <= 0;
        y       <= 0;
        st      <= 1;
        zf      <= 0;
        cf      <= 0;
        vf      <= 0;
        sf      <= 0;
        sb      <= 0;
        th      <= 0;
        tl      <= 0;
        tpre    <= 0;
        pio     <= 0;
        pend    <= 0;
        in_irq  <= 0;
        si_ptr  <= 0;
        ph2     <= 0;
        op_l    <= 0;
        irq_cnt <= 0;
        sb_cnt  <= 0;
        o_out   <= 8'hff;     // output ports are high during reset
        p_out   <= 4'hf;
        r_out   <= 16'hffff;
    end else if( cen ) begin
        // timer/counter
        if( mc && pio[7] ) tpre <= tpre_hit ? {PSW{1'b0}} : tpre+1'd1;
        {th,tl} <= tsum[7:0];
        // serial port
        if( ser_tick ) sb_cnt <= ser_full ? sb_cnt : sb_cnt+3'd1;
        if( ser_on   ) sb     <= {si, sb[3:1]};
        pend <= pend_all;
        // instruction sequencing
        if( mc ) begin
            if( idle ) begin
                irq_cnt <= irq_cnt-3'd1;
            end else if( !ph2 && two_byte ) begin
                op_l <= rom_data;
                ph2  <= 1;
                pc   <= pc1;
            end
        end
        if( exec ) begin
            ph2 <= 0;
            pc  <= nx_pc;
            a   <= nx_a;
            x   <= nx_x;
            y   <= nx_y;
            st  <= nx_st;
            zf  <= nx_zf;
            cf  <= nx_cf;
            pio <= nx_pio;
            if( sb_we ) sb <= nx_sb;
            if( vf_clr ) vf <= 0;
            if( sf_clr ) begin
                sf <= 0;
                if( sf ) sb_cnt <= 0;
            end
            if( irq_ret ) in_irq <= 0;
            if( push ) si_ptr <= si_ptr+2'd1;
            if( pop ) si_ptr <= si_ptr-2'd1;
            if( wr_o ) begin
                if( cf ) o_out[7:4] <= a; else o_out[3:0] <= a;
            end
            if( wr_p ) p_out <= a;
            if( wr_r ) r_out[ {y[1:0],2'd0} +: 4 ] <= a;
            if( set_r | rst_r ) r_out[r_bit] <= set_r;
            if( take ) begin
                si_ptr  <= sp_irq+2'd1;
                pc      <= take_set[2] ? 11'd2 : take_set[1] ? 11'd4 : 11'd6;
                st      <= 1;
                in_irq  <= 1;
                pend    <= 0;
                irq_cnt <= IRQ_LEN;
            end
        end
        // flags set by the timer and serial port win over TSTV/TSTS
        if( tmr_ev ) vf <= 1;
        if( ser_ev ) sf <= 1;
    end
end

`ifdef SIMULATION
// Uses that the module does not model (see README.md)
reg mc_l, sc_warn;

initial begin
    sc_warn = 0;
    if( PLA!=0 ) begin
        $display("ERROR: %m the 8-bit output PLA mask option is not modelled");
        $finish;
    end
    if( SO_LATCH!=0 ) begin
        $display("ERROR: %m the SO output latch mask option is not modelled");
        $finish;
    end
    if( PINS!=42 && PINS!=28 ) begin
        $display("ERROR: %m PINS must be 42 or 28");
        $finish;
    end
end

always @(posedge clk) begin
    mc_l <= mc && !rst;
    if( !rst ) begin
        if( mc && mc_l ) begin
            $display("ERROR: %m two machine cycles ended on consecutive clk cycles. With CEN_DIV=1, cen must be low between pulses");
            $finish;
        end
        if( pio[3] ) begin
            $display("ERROR: %m EN enabled the TO output, which is not modelled");
            $finish;
        end
        if( pio[5] && pio[4] ) begin
            $display("ERROR: %m serial port enabled with internal and external shift clocks at once");
            $finish;
        end
        if( pio[7] && pio[6] ) begin
            $display("ERROR: %m timer and counter modes enabled at once");
            $finish;
        end
        if( PINS==28 && pio[5:4]!=0 ) begin
            $display("ERROR: %m serial port enabled, but the MB8842/44 have no serial port pins");
            $finish;
        end
        if( PINS==28 && ((pio[6] && !r_out[9]) || (pio[2] && !r_out[10])) ) begin
            $display("ERROR: %m R9/TC or R10/IRQ: the R output is low while the shared input is enabled. The pin selection is not modelled");
            $finish;
        end
        if( pio[5] && !sc_warn ) begin
            $display("WARNING: %m internal shift clock enabled: the SC output pin is not modelled");
            sc_warn <= 1;
        end
    end
end
`endif

endmodule
