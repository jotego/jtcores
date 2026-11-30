`timescale 1ns/1ps

// jtz8000 timing bench (jotego/jtcores#272)
//
// Measures every entry of gen/timing.lst (generated from zilog_cycles.csv and
// cases.yaml by jtz8000test) and compares it with the Zilog clock count:
//   cycles = cen steps between the sim_ni pulse of the measured instruction
//            and the next sim_ni pulse, divided by 4
// with WAIT low and an ideal memory. RESET is measured from the release of
// rst to the first sim_ni and includes the first instruction fetch.
//
// Per entry the CPU is reset with the PC vector pointing at the entry's
// program, and the memory is restored from gen/timing.hex. An entry whose
// instruction has no microcode yet halts: that is reported as todo when the
// form is todo in tests.yaml, and as FAIL when it is done.
//
// Negative control, run on every pass: one done entry is measured again with
// WAIT held for one T-state on every transaction: the bench must see exactly
// +4 steps per transaction and must flag it as a mismatch.
// A todo entry that matches (XOK) fails the run unless ALLOW_XOK is defined.
// sim_ni is registered, so CEN_DIV must be at least 2 (jtz8000_tb.vh checks).

module test;

`ifndef GENDIR
    `define GENDIR "gen"
`endif
`ifndef MAXSTEPS
    `define MAXSTEPS 20000
`endif

`include "jtz8000_tb.vh"

localparam KIND_NORMAL=0, KIND_RESET=1, KIND_NVI=2;

reg  [15:0] mem0[0:32767];
reg  [8*64-1:0]  name, ctrl_name;
reg  [8*256-1:0] fname;
integer lst, kind, start, meas, endpc, next, expected, todo;
integer n_ok=0, n_fail=0, n_todo=0, n_xok=0, n_info=0, n_neg=0;
integer ctrl_start=-1, ctrl_meas, ctrl_end, ctrl_next, ctrl_exp;
// results of one run
integer r_dt, r_next, r_trs, r_status; // status: 0 measured, 1 halted, 2 timeout, 3 not reached
reg     last_ni;

function timing_ok(input integer dt, input integer exp);
    timing_ok = dt==exp && dt%4==0;
endfunction

initial begin
    $sformat(fname, "%0s/timing.hex", `GENDIR);
    $readmemh(fname, mem0);
    $sformat(fname, "%0s/timing.lst", `GENDIR);
    lst = $fopen(fname, "r");
    if( lst==0 ) begin
        $display("Cannot open %0s\nFAIL", fname);
        $finish;
    end
    while( $fscanf(lst, "%s %h %h %h %h %h %h %h\n", name, kind, start, meas, endpc, next, expected, todo)==8 ) begin
        case( kind )
            KIND_RESET:  run_reset;
            KIND_NVI:    begin n_info=n_info+1; $display("  info  %0s: checked by the bus bench", name); end
            default:     run_entry;
        endcase
    end
    $fclose(lst);
    wait_control;
    n_fail = n_fail + check_cdrop(0);
    $display("timing: %0d ok, %0d FAIL, %0d todo, %0d XOK (todo entries that match), %0d negative control",
        n_ok, n_fail, n_todo, n_xok, n_neg);
`ifndef ALLOW_XOK
    if( n_xok>0 ) begin
        $display("%0d todo entries match: set their forms to done in tests.yaml (or define ALLOW_XOK)", n_xok);
        n_fail = n_fail+n_xok;
    end
`endif
    if( n_fail==0 && n_ok+n_todo+n_xok>0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

task restore_mem(input integer pc);
    integer k;
    begin
        for( k=0; k<32768; k=k+1 ) mem[k] = mem0[k];
        mem[2] = pc[15:0]; // PC vector at 0004
    end
endtask

// run one program and measure the instruction at mpc
task measure(input integer spc, input integer mpc, input integer epc);
    integer steps, t0, seen, finished, pc, ni, trs0;
    begin
        restore_mem(spc);
        cpu_reset;
        steps=0; seen=0; finished=0; last_ni=0;
        r_status=3; r_dt=-1; r_next=-1; r_trs=0;
        while( !finished ) begin
            @(posedge clk);
            ni      = `CPU.sim_ni && !last_ni;
            last_ni = `CPU.sim_ni;
            pc      = `CPU.sim_pc;
            if( cen ) steps = steps+1;
            #1;
            if( ni ) begin
                if( seen==1 ) begin
                    r_dt = steps-t0; r_next = pc; r_trs = tr_count-trs0;
                    r_status = 0; seen = 2;
                end
                if( pc==mpc && seen==0 ) begin
                    t0 = steps; trs0 = tr_count; seen = 1;
                end
                if( pc==epc ) finished = 1;
            end
            if( `CPU.sim_halted ) begin
                if( seen!=2 ) r_status = 1;
                finished = 1;
            end
            if( steps>`MAXSTEPS ) begin
                if( seen!=2 ) r_status = 2;
                finished = 1;
            end
        end
    end
endtask

task report(input integer ok, input [8*80-1:0] why);
    begin
        if( todo ) begin
            if( ok ) begin n_xok=n_xok+1; $display("  XOK   %0s (marked todo, but matches)", name); end
            else begin n_todo=n_todo+1; $display("  todo  %0s: %0s", name, why); end
        end else begin
            if( ok ) begin n_ok=n_ok+1; $display("  ok    %0s", name); end
            else begin n_fail=n_fail+1; $display("  FAIL  %0s: %0s", name, why); end
        end
    end
endtask

task run_entry;
    reg [8*80-1:0] why;
    integer ok;
    begin
        measure(start, meas, endpc);
        ok = 0;
        case( r_status )
            1: why = "halted";
            2: why = "timeout";
            3: why = "the measured instruction did not complete";
            default: begin
                if( r_next!=next ) $sformat(why, "next instruction at %04X, expected %04X", r_next[15:0], next[15:0]);
                else if( !timing_ok(r_dt, expected) ) $sformat(why, "%0d steps (%0d.%0d T), expected %0d T", r_dt, r_dt/4, r_dt%4*25, expected/4);
                else ok = 1;
            end
        endcase
        report(ok, why);
        if( ok && !todo && ctrl_start<0 ) begin
            ctrl_start=start; ctrl_meas=meas; ctrl_end=endpc; ctrl_next=next; ctrl_exp=expected; ctrl_name=name;
        end
    end
endtask

// RESET: cen steps with rst low up to and including the ni step that
// dispatches the first instruction (sim_ni pulses after it). The Zilog figure
// (9 clocks to IF1) plus the IF1 itself is the cost: 12 T = 48 steps.
task run_reset;
    integer steps, finished, ok;
    reg [8*80-1:0] why;
    begin
        restore_mem(meas);
        cpu_reset;
        steps=0; finished=0; last_ni=0; ok=0;
        while( !finished ) begin
            @(posedge clk);
            if( cen ) steps = steps+1;
            if( `CPU.sim_ni && !last_ni ) begin
                finished = 1;
                if( `CPU.sim_pc!=meas ) $sformat(why, "first instruction at %04X, expected %04X", `CPU.sim_pc, meas[15:0]);
                else if( steps!=expected ) $sformat(why, "%0d steps to the first sim_ni, expected %0d", steps, expected);
                else ok = 1;
            end
            last_ni = `CPU.sim_ni;
            if( `CPU.sim_halted ) begin finished=1; why="halted"; end
            if( steps>`MAXSTEPS ) begin finished=1; why="timeout"; end
        end
        report(ok, why);
    end
endtask

// WAIT negative control: one T-state of WAIT per transaction must add
// exactly 4 steps per transaction, and the comparison must flag it
task wait_control;
    integer base;
    begin
        if( ctrl_start<0 ) begin
            $display("  no done entry passed: WAIT negative control not run");
        end else begin
            inject = 1; wait_k = 1;
            measure(ctrl_start, ctrl_meas, ctrl_end);
            inject = 0; wait_k = 0;
            base = ctrl_exp + 4*r_trs;
            if( r_status!=0 || r_dt!=base || timing_ok(r_dt, ctrl_exp) || r_trs<1 ) begin
                $display("  FAIL  WAIT negative control on %0s: %0d steps for %0d transactions, expected %0d",
                    ctrl_name, r_dt, r_trs, base);
                n_fail = n_fail+1;
            end else begin
                $display("  ok    WAIT negative control on %0s: +%0d steps for %0d transactions, flagged as a mismatch",
                    ctrl_name, r_dt-ctrl_exp, r_trs);
                n_neg = n_neg+1;
            end
        end
    end
endtask

`ifdef DUMP
initial begin
    $dumpfile("test.lxt");
    $dumpvars;
end
`endif

endmodule
