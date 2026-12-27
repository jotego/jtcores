/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

// jtz8000 bring-up bench: runs test.bin on jtz8000 with an ideal memory and
// prints one line per instruction with the steps it took (trace.txt), plus the
// bus transactions (bus.txt).
// Macros: CENDIV  clocks per step (default 2, at least 2; 4 or more to replay latency)
//         WAITS   WAIT T-states on the data read of the instruction at WAITME
//         OKLAT   memory latency in clocks, absorbed by jtz8000_cenwrap
`timescale 1ns/1ps

module test;

`ifndef CENDIV
`define CENDIV 2
`endif
`ifndef WAITS
`define WAITS 0
`endif
`ifndef OKLAT
`define OKLAT 0
`endif

localparam [15:0] WAITME = 16'h0176,  // ld r12,data
                  SPIN   = 16'h017e,
                  DATA   = 16'h018e,
                  IDENT  = 16'h1357;  // NVI identifier

reg         clk=0, rst=1, cen=0, nvi=0, ok;
reg  [15:0] mem[0:32767];
reg  [ 7:0] bytes[0:65535];
reg  [15:0] din;
reg  [ 7:0] cendiv=0, latcnt=0;
integer     steps=0, nominal=0, last_ev=0, waits_left=`WAITS, spins=0,
            fbin, nrd, k, ftrace, fbus, errors=0, first_if1=-1,
            stalls=0, maxmiss=0;
reg         as_l=0, started=0, prev_int=0;
reg  [15:0] prev_pc=0;
wire [15:0] addr, dout;
wire [ 3:0] st;
wire        rd, wr, bw, as, ds, ns, cpu_step;
wire        bwait;

assign cpu_step = uut.cen_cpu;
assign bwait    = waits_left!=0 && rd && st==4'b1000 && addr==DATA
                  && uut.u_core.u_regs.ipc==WAITME;

initial begin
    for( k=0; k<65536; k=k+1 ) bytes[k] = 8'hff;
    fbin = $fopen("test.bin","rb");
    nrd  = $fread(bytes, fbin);
    $fclose(fbin);
    for( k=0; k<32768; k=k+1 ) mem[k] = { bytes[2*k], bytes[2*k+1] };
    ftrace = $fopen("trace.txt","w");
    fbus   = $fopen("bus.txt","w");
    #100 rst = 0;
end

always #5 clk = ~clk;

always @(posedge clk) begin
    cendiv <= cendiv==`CENDIV-1 ? 8'd0 : cendiv+8'd1;
    cen    <= cendiv==0;
end

// memory
always @* begin
    din = st==4'b0110 ? IDENT : mem[addr[15:1]];
    ok  = latcnt >= `OKLAT;
end

always @(posedge clk) begin
    latcnt <= as ? 8'd0 : (latcnt==8'hff ? latcnt : latcnt+8'd1);
    if( cpu_step && uut.bcap && wr ) begin
        if( !bw )           mem[addr[15:1]]       <= dout;
        else if( addr[0] )  mem[addr[15:1]][ 7:0] <= dout[7:0];
        else                mem[addr[15:1]][15:8] <= dout[15:8];
    end
end

// WAIT states: count the T-states that the core has frozen
always @(posedge clk) begin
    if( cpu_step && uut.u_core.u_bus.smp && bwait && uut.u_core.u_bus.wcnt==0 )
        waits_left <= waits_left-1;
end

// timing
always @(posedge clk) if( !rst ) begin
    if( cen ) nominal <= nominal+1;
    if( cen && uut.u_cenwrap.stall ) stalls <= stalls+1;
    if( uut.u_cenwrap.miss > maxmiss ) maxmiss <= uut.u_cenwrap.miss;
    if( cpu_step ) steps <= steps+1;
    as_l <= as;
    if( as && !as_l ) begin
        $fdisplay(fbus,"%6d st=%b addr=%04X %s%s bw=%0d ns=%0d dout=%04X", steps, st, addr,
                  rd ? "rd" : "  ", wr ? "wr" : "  ", bw, ns, dout);
        if( st==4'b1101 && first_if1<0 ) first_if1 <= steps;
    end
    if( uut.u_core.sim_ni || uut.u_core.sim_int ) begin
        // the event comes one clock after the step, so steps already counts it
        // cost of the previous instruction (or interrupt entry, or reset)
        if( !started )
            $fdisplay(ftrace,"RESET %0d", steps-last_ev);
        else if( prev_int )
            $fdisplay(ftrace,"NVI %0d", steps-last_ev);
        else
            $fdisplay(ftrace,"%04X %0d", prev_pc, steps-last_ev);
        last_ev  <= steps;
        started  <= 1;
        prev_pc  <= uut.u_core.sim_pc;
        prev_int <= uut.u_core.sim_int;
    end
end

// NVI: raised on the third pass through the spin loop, dropped at the entry
always @(posedge clk) begin
    if( uut.u_core.sim_ni && uut.u_core.sim_pc==SPIN ) spins <= spins+1;
    if( spins==3 ) nvi <= 1;
    if( uut.u_core.sim_int ) nvi <= 0;
end

task check(input [15:0] got, input [15:0] exp, input [8*8-1:0] name);
    if( got!==exp ) begin
        $display("FAIL %0s = %04X, expected %04X", name, got, exp);
        errors = errors+1;
    end
endtask

always @(posedge clk) if( uut.u_core.sim_halted ) begin
    check( uut.u_core.u_regs.r[ 0], 16'h79bd, "r0"  );
    check( uut.u_core.u_regs.r[ 1], 16'h5537, "r1"  );
    check( uut.u_core.u_regs.r[ 2], 16'haa56, "r2"  );
    check( uut.u_core.u_regs.r[ 3], 16'h018e, "r3"  );
    check( uut.u_core.u_regs.r[ 4], 16'h5555, "r4"  );
    check( uut.u_core.u_regs.r[ 5], 16'h001e, "r5"  );
    check( uut.u_core.u_regs.r[ 6], 16'h5509, "r6"  );
    check( uut.u_core.u_regs.r[ 7], 16'h0002, "r7"  );
    check( uut.u_core.u_regs.r[ 8], 16'h0192, "r8"  );
    check( uut.u_core.u_regs.r[ 9], 16'haaaa, "r9"  );
    check( uut.u_core.u_regs.r[10], 16'h0000, "r10" );
    check( uut.u_core.u_regs.r[11], 16'h1256, "r11" );
    check( uut.u_core.u_regs.r[12], 16'h5555, "r12" );
    check( uut.u_core.u_regs.r[13], 16'habcd, "r13" );
    check( uut.u_core.u_regs.r[14], 16'habcd, "r14" );
    check( uut.u_core.u_regs.r[15], 16'h7ffa, "r15" );
    check( uut.u_core.u_regs.fcw,   16'h4020, "fcw" );
    check( mem[16'h192>>1], 16'h1256, "var"   );
    check( mem[16'h194>>1], 16'h1234, "var+2" );
    check( mem[16'h196>>1], 16'haaaa, "var+4" );
    check( mem[16'h7ffe>>1], SPIN+16'd6, "push pc" ); // jr: nvi seen 5 steps before its IF1
    check( mem[16'h7ffc>>1], 16'h4840,"push fcw");   // Z from cp r13,#0
    check( mem[16'h7ffa>>1], IDENT,   "push id" );
    check( uut.u_core.u_regs.pc, 16'h0188, "pc" );  // after the halt IF1
    $display("reset to first IF1: %0d steps (%0d clocks)", first_if1, first_if1/4);
    $display("steps %0d, nominal step enables %0d, held by the latency wrapper %0d (max debt %0d)",
             steps, nominal, stalls, maxmiss);
    if( uut.u_cenwrap.ovf ) begin
        $display("FAIL the latency wrapper overflowed: CPU time was lost");
        errors = errors+1;
    end
    if( first_if1!=36 ) begin
        $display("FAIL reset to first IF1 should be 9 clocks");
        errors = errors+1;
    end
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $fclose(ftrace);
    $fclose(fbus);
    $finish;
end

initial begin
    #20_000_000 $display("FAIL timeout");
    $finish;
end

jtz8000 uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .bwait      ( bwait     ),
    .nvi        ( nvi       ),
    .ok         ( ok        ),
    .din        ( din       ),
    .addr       ( addr      ),
    .dout       ( dout      ),
    .rd         ( rd        ),
    .wr         ( wr        ),
    .bw         ( bw        ),
    .as         ( as        ),
    .ds         ( ds        ),
    .st         ( st        ),
    .ns         ( ns        )
);

endmodule
