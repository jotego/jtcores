// jtz8000 functional suite, included by func/test.v and wrap/test.v.
// Runs every test listed in gen/func.lst (generated from tests.yaml by
// jtz8000test func). See ver/z8002/README.md.
//
// Per test: load gen/<name>.hex, reset the CPU, and at every instruction
// boundary (sim_ni) check the instruction that just finished against
// gen/<name>.chk. A test ends when the CPU reaches the "done" label, or
// halts (sim_halted) on an expect: halt test.
//
// Result words per test: ok, FAIL, todo (marked todo and not passing, with
// the reason), XOK (marked todo but passing: flip it to done). The run prints
// PASS only when no test reports FAIL, and no test reports XOK unless
// ALLOW_XOK is defined (sim.sh defines it for local work).
//
// FUNC_WAIT=k injects k WAIT states on every transaction (core bench only).
// With JTZ_DUAL, CPU 1 runs the same program and must end with the same
// registers as CPU 0.

`ifndef GENDIR
    `define GENDIR "gen"
`endif
`ifndef MAXSTEPS
    `define MAXSTEPS 40000
`endif

`include "jtz8000_tb.vh"

localparam MAXL=256, MAXC=256, MAXM=1024;

reg  [8*64-1:0] name;
reg  [8*256-1:0] fname;
integer lst, chk, rdcnt, todo, expect_halt;
integer n_ok=0, n_fail=0, n_todo=0, n_xok=0;
// check file contents
integer endpc, haltpc, nlines, nchecks;
integer l_pc[0:MAXL-1], l_times[0:MAXL-1], l_cnt[0:MAXL-1];
integer c_pc[0:MAXC-1], c_fm[0:MAXC-1], c_fv[0:MAXC-1], c_pm[0:MAXC-1], c_pv[0:MAXC-1];
integer c_nmem[0:MAXC-1], c_mfirst[0:MAXC-1];
integer c_rm[0:MAXC*16-1], c_rv[0:MAXC*16-1];
integer m_addr[0:MAXM-1], m_size[0:MAXM-1], m_val[0:MAXM-1];
integer idv;
// run state
reg     failed;
reg     last_ni;
reg [8*120-1:0] reason;
`ifdef JTZ_WRAP
// clocks at the capture step with the memory not ready: the wrapper must
// hold the core there (cen_in is delayed inside cenwrap, so cen and cen_cpu
// cannot be compared directly)
integer stalls=0;
always @(posedge clk) if( !rst && bcap && (rd || wr) && !ok ) stalls <= stalls+1;
`endif

initial begin
`ifdef FUNC_WAIT
    inject = `FUNC_WAIT>0;
    wait_k = `FUNC_WAIT;
`endif
end

initial begin
    $sformat(fname, "%0s/func.lst", `GENDIR);
    lst = $fopen(fname, "r");
    if( lst==0 ) begin
        $display("Cannot open %0s\nFAIL", fname);
        $finish;
    end
    while( $fscanf(lst, "%s %d %d\n", name, todo, expect_halt)==3 ) begin
        run_test;
    end
    $fclose(lst);
    $display("functional: %0d ok, %0d FAIL, %0d todo, %0d XOK (todo tests that pass)",
        n_ok, n_fail, n_todo, n_xok);
    n_fail = n_fail + check_cdrop(0);
`ifdef JTZ_WRAP
    $display("the memory was late at the capture step on %0d clocks", stalls);
    if( `OKLAT>0 && stalls==0 ) begin
        $display("the slow memory never stalled the CPU: raise OKLAT");
        n_fail = n_fail+1;
    end
    if( `OKLAT==0 && stalls>0 ) begin
        $display("the memory was late although OKLAT=0");
        n_fail = n_fail+1;
    end
`endif
`ifndef ALLOW_XOK
    if( n_xok>0 ) begin
        $display("%0d tests marked todo pass: set them to done in tests.yaml (or define ALLOW_XOK)", n_xok);
        n_fail = n_fail+n_xok;
    end
`endif
    if( n_fail==0 && n_ok+n_xok+n_todo>0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

task load_test;
    integer k, j, m, a0, a1, a2, a3, a4, a5;
    begin
        $sformat(fname, "%0s/%0s.hex", `GENDIR, name);
        $readmemh(fname, mem);
        $sformat(fname, "%0s/%0s.chk", `GENDIR, name);
        chk = $fopen(fname, "r");
        if( chk==0 ) begin
            $display("Cannot open %0s\nFAIL", fname);
            $finish;
        end
        rdcnt = $fscanf(chk, "%h %h %h %h %h", endpc, haltpc, idv, nlines, nchecks);
        nvi_id = idv[15:0];
        for( k=0; k<nlines; k=k+1 ) begin
            rdcnt = $fscanf(chk, "%h %h", a0, a1);
            l_pc[k] = a0; l_times[k] = a1; l_cnt[k] = 0;
        end
        m = 0;
        for( k=0; k<nchecks; k=k+1 ) begin
            rdcnt = $fscanf(chk, "%h %h %h %h %h %h", a0, a1, a2, a3, a4, a5);
            c_pc[k] = a0; c_fm[k] = a1; c_fv[k] = a2; c_pm[k] = a3; c_pv[k] = a4; c_nmem[k] = a5;
            for( j=0; j<16; j=j+1 ) begin
                rdcnt = $fscanf(chk, "%h %h", a0, a1);
                c_rm[k*16+j] = a0; c_rv[k*16+j] = a1;
            end
            c_mfirst[k] = m;
            for( j=0; j<c_nmem[k]; j=j+1 ) begin
                rdcnt = $fscanf(chk, "%h %h %h", a0, a1, a2);
                m_addr[m] = a0; m_size[m] = a1; m_val[m] = a2;
                m = m+1;
            end
        end
        $fclose(chk);
    end
endtask

function integer line_of(input integer pc);
    integer k;
    begin
        line_of = -1;
        for( k=0; k<nlines; k=k+1 ) if( l_pc[k]==pc ) line_of = k;
    end
endfunction

function integer check_of(input integer pc);
    integer k;
    begin
        check_of = -1;
        for( k=0; k<nchecks; k=k+1 ) if( c_pc[k]==pc ) check_of = k;
    end
endfunction

// note_fail keeps the first reason, and prints every failure of a done test
task note_fail(input [8*120-1:0] msg);
    begin
        if( !failed ) reason = msg;
        failed = 1;
        if( !todo || `ifdef VERBOSE_TODO 1 `else 0 `endif ) $display("    %0s: %0s", name, msg);
    end
endtask

task error(input [8*120-1:0] msg, input integer pc, input integer got, input integer exp);
    reg [8*120-1:0] m;
    begin
        $sformat(m, "%0s after the instruction at %04X: got %0X, expected %0X", msg, pc[15:0], got, exp);
        note_fail(m);
    end
endtask

// compare the state after the instruction at pc with check k
task compare(input integer pc, input integer k);
    integer j, mi, a, got;
    begin
        for( j=0; j<16; j=j+1 ) begin
            got = cpu_reg(j);
            if( (got & c_rm[k*16+j]) != c_rv[k*16+j] ) begin
                $sformat(fname, "r%0d (mask %04X)", j, c_rm[k*16+j]);
                error(fname, pc, got, c_rv[k*16+j]);
            end
        end
        got = cpu_fcw(0);
        if( (got & c_fm[k]) != c_fv[k] ) begin
            $sformat(fname, "FCW (mask %04X, flags C Z S P/V D H = bits 7-2)", c_fm[k]);
            error(fname, pc, got & c_fm[k], c_fv[k]);
        end
        got = cpu_psap(0);
        if( (got & c_pm[k]) != c_pv[k] ) error("PSAP", pc, got, c_pv[k]);
        for( mi=c_mfirst[k]; mi<c_mfirst[k]+c_nmem[k]; mi=mi+1 ) begin
            a = m_addr[mi];
            case( m_size[mi] )
                1: got = mem_byte(a);
                2: got = mem[a>>1];
                default: got = {mem[a>>1], mem[(a>>1)+1]};
            endcase
            if( got != m_val[mi] ) begin
                $sformat(fname, "memory %04X (%0d bytes)", a, m_size[mi]);
                error(fname, pc, got, m_val[mi]);
            end
        end
    end
endtask

task run_test;
    integer steps, prev_pc, pc, ir, l, k, finished, halted, ni, intr;
    begin
        load_test;
`ifdef JTZ_DUAL
        for( k=0; k<32768; k=k+1 ) mem1[k] = mem[k];
`endif
        failed = 0; finished = 0; prev_pc = -1; steps = 0; last_ni = 0; reason = "";
        cpu_reset;
        while( !finished ) begin
            @(posedge clk);
            ni     = `CPU.sim_ni && !last_ni;
            last_ni= `CPU.sim_ni;
            intr   = `CPU.sim_int;
            pc     = `CPU.sim_pc;
            ir     = `CPU.sim_ir;
            halted = `CPU.sim_halted;
            if( cen ) steps = steps+1;
            // No delay here: the state is read before this edge's updates, so
            // it is the state right after the ni step even when the core
            // runs a step on this clock (cenwrap replays steps back to back).
            // sim_int: the instruction before ends and the interrupt entry starts
            if( intr && prev_pc>=0 ) begin
                l = line_of(prev_pc);
                l_cnt[l] = l_cnt[l]+1;
                if( l_cnt[l]==l_times[l] ) begin
                    k = check_of(prev_pc);
                    if( k>=0 ) compare(prev_pc, k);
                end
                prev_pc = -1;
            end
            if( ni ) begin
                if( prev_pc>=0 ) begin
                    l = line_of(prev_pc);
                    l_cnt[l] = l_cnt[l]+1;
                    if( l_cnt[l]==l_times[l] ) begin
                        k = check_of(prev_pc);
                        if( k>=0 ) compare(prev_pc, k);
                    end
                end
                if( pc==endpc ) begin
                    finished = 1;
                    if( expect_halt ) error("expected a halt but reached the end", prev_pc, pc, haltpc);
                end else if( line_of(pc)<0 && !(expect_halt && pc==haltpc) ) begin
                    error("execution reached an unexpected address", prev_pc, pc, 0);
                    finished = 1;
                end
                prev_pc = pc;
            end
            if( halted && !finished ) begin
                finished = 1;
                if( !expect_halt || pc!=haltpc ) begin
                    $sformat(fname, "halted at %04X, opcode %04X", pc[15:0], ir[15:0]);
                    note_fail(fname);
                end
            end
            if( steps > `MAXSTEPS ) begin
                $sformat(fname, "timeout at %04X", pc[15:0]);
                note_fail(fname);
                finished = 1;
            end
        end
        // every instruction line must have run the expected number of times
        for( l=0; l<nlines; l=l+1 ) begin
            if( !failed && l_times[l]!=16'hFFFF && l_cnt[l]!=l_times[l] ) begin
                $sformat(fname, "the instruction at %04X ran %0d times, expected %0d", l_pc[l][15:0], l_cnt[l], l_times[l]);
                note_fail(fname);
            end
        end
`ifdef JTZ_DUAL
        if( !failed && !expect_halt ) check_cpu1;
`endif
`ifdef JTZ_WRAP
        if( uut.u_cenwrap.ovf ) note_fail("jtz8000_cenwrap lost steps (ovf)");
`endif
        if( todo ) begin
            if( failed ) begin n_todo=n_todo+1; $display("  todo  %0s: %0s", name, reason); end
            else begin n_xok=n_xok+1; $display("  XOK   %0s (marked todo, but passes)", name); end
        end else begin
            if( failed ) begin n_fail=n_fail+1; $display("  FAIL  %0s", name); end
            else begin n_ok=n_ok+1; $display("  ok    %0s", name); end
        end
    end
endtask

`ifdef JTZ_DUAL
// CPU 1 must reach the end too, with the same registers as CPU 0
task check_cpu1;
    integer n, t, seen, l1;
    begin
        seen = 0; t = 0; l1 = 0;
        while( !seen && t<`MAXSTEPS*`CEN_DIV ) begin
            @(posedge clk);
            if( uut.u_core1.sim_ni && !l1 && uut.u_core1.sim_pc==endpc ) seen = 1;
            l1 = uut.u_core1.sim_ni;
            t = t+1;
        end
        #1;
        if( !seen ) note_fail("CPU 1 did not reach the end");
        else for( n=0; n<16; n=n+1 ) if( uut.u_core1.u_regs.r[n]!==cpu_reg(n) ) begin
            $sformat(fname, "CPU 1 ends with r%0d=%04X, CPU 0 with %04X", n, uut.u_core1.u_regs.r[n], cpu_reg(n));
            note_fail(fname);
        end
    end
endtask
`endif

`ifdef DUMP
initial begin
    $dumpfile("test.lxt");
    $dumpvars;
end
`endif

endmodule
