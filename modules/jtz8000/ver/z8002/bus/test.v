`timescale 1ns/1ps

// jtz8000 bus-sequence bench (jotego/jtcores#272)
//
// For every entry of gen/timing.lst it runs the program with WAIT off, with
// WAIT held for k=1 and k=2 extra T-states on every transaction, with WAIT
// high only at step 5 and with WAIT high only at steps 4, 6 and 7, and checks
// the transactions that start between the measured instruction's sim_ni
// pulse and the next one (see README.md):
//   - count, order, status (ST3-0), address, byte/word, read/write, N/S and
//     the written data, against gen/bus.exp; status and address stable from
//     the AS step;
//   - the step of every AS/DS/rd/wr/bcap edge relative to the transaction
//     start (the step in which AS goes active), pinned to the contract;
//   - with WAIT: the same transactions, edges before T2 unchanged, edges in
//     T3 (and the capture) delayed by exactly 4k steps, and the instruction
//     longer by exactly 4k steps per transaction; WAIT is sampled at step 5
//     only.
// The RESET entry checks the PSA reads and the first IF1, the NVI_ACK entry
// the whole interrupt entry. din is valid only during the capture step.

module test;

`ifndef GENDIR
    `define GENDIR "gen"
`endif
`ifndef MAXSTEPS
    `define MAXSTEPS 20000
`endif

`ifndef TIGHT_DIN
    `define TIGHT_DIN
`endif
`include "jtz8000_tb.vh"

localparam KIND_NORMAL=0, KIND_RESET=1, KIND_NVI=2;

// Pinned edge steps, counted from the step in which AS goes active (plan.md,
// contract updates of the Phase 2 review; Zilog Fig. 9-3). "Off" is the first
// step with the strobe inactive: DS covers 4-9 on a read, 6-9 on a write and
// about 20-29 on the NVI acknowledge (checked +-2); AS covers 0-1.
`ifndef BUS_ASOFF
    `define BUS_ASOFF     2
`endif
`ifndef BUS_RD_DSON
    `define BUS_RD_DSON   4
`endif
`ifndef BUS_WR_DSON
    `define BUS_WR_DSON   6
`endif
`ifndef BUS_DSOFF
    `define BUS_DSOFF     10
`endif
`ifndef BUS_ACK_DSON
    `define BUS_ACK_DSON  20
`endif
`ifndef BUS_ACK_DSOFF
    `define BUS_ACK_DSOFF 30
`endif
localparam MAXT=24, NRUN=5, RUN_PIN5=3, RUN_PIN467=4;
// edge indexes
localparam E_ASOFF=0, E_DSON=1, E_DSOFF=2, E_RWON=3, E_BCAP=4, E_RWOFF=5, E_END=6, NE=7;
localparam BUS_ANY_ST=1, BUS_ANY_ADDR=2;

reg  [15:0] mem0[0:32767];
reg  [8*64-1:0]  name;
reg  [8*256-1:0] fname;
integer lst, exp_f, kind, start, meas, endpc, next, expected, todo, rdcnt;
integer n_ok=0, n_fail=0, n_todo=0, n_xok=0;
// expected transactions
integer x_n, x_st[0:MAXT-1], x_wr[0:MAXT-1], x_b[0:MAXT-1], x_a[0:MAXT-1], x_hv[0:MAXT-1], x_v[0:MAXT-1], x_f[0:MAXT-1];
// recorded transactions, per run k (0-2: WAIT window k, 3: WAIT at step 5, 4: WAIT at 4,6,7)
integer t_n[0:NRUN-1], t_dt[0:NRUN-1], t_status[0:NRUN-1];
integer t_st[0:NRUN*MAXT-1], t_wr[0:NRUN*MAXT-1], t_b[0:NRUN*MAXT-1], t_a[0:NRUN*MAXT-1], t_d[0:NRUN*MAXT-1];
integer t_ns[0:NRUN*MAXT-1], t_bc[0:NRUN*MAXT-1], t_uns[0:NRUN*MAXT-1];
integer t_rel[0:NRUN*MAXT-1];     // start step relative to the measured sim_ni
integer t_e[0:NRUN*MAXT*NE-1];    // edge steps
integer t_ack[0:NRUN-1];          // index of the NVI acknowledge
// reference edges per kind (0 read, 1 write, 2 ack), from the first transaction seen
integer ref_set[0:2], ref_e[0:3*NE-1];
// recorder state
reg     rec=0;
integer steps;
reg     p_as, p_ds, p_rw;
reg     last_ni;
reg     failed;
reg [8*120-1:0] why;

initial begin
    ref_set[0]=0; ref_set[1]=0; ref_set[2]=0;
    $sformat(fname, "%0s/timing.hex", `GENDIR);
    $readmemh(fname, mem0);
    $sformat(fname, "%0s/bus.exp", `GENDIR);
    exp_f = $fopen(fname, "r");
    $sformat(fname, "%0s/timing.lst", `GENDIR);
    lst = $fopen(fname, "r");
    if( lst==0 || exp_f==0 ) begin
        $display("Cannot open the generated files in %0s\nFAIL", `GENDIR);
        $finish;
    end
    while( $fscanf(lst, "%s %h %h %h %h %h %h %h\n", name, kind, start, meas, endpc, next, expected, todo)==8 ) begin
        read_expected;
        run_entry;
    end
    n_fail = n_fail + check_cdrop(0);
    $display("bus: %0d ok, %0d FAIL, %0d todo, %0d XOK (todo entries that pass)", n_ok, n_fail, n_todo, n_xok);
`ifndef ALLOW_XOK
    if( n_xok>0 ) begin
        $display("%0d todo entries pass: set their forms to done in tests.yaml (or define ALLOW_XOK)", n_xok);
        n_fail = n_fail+n_xok;
    end
`endif
    if( n_fail==0 && n_ok+n_todo+n_xok>0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

task read_expected;
    integer k, a0, a1, a2, a3, a4, a5, a6;
    begin
        rdcnt = $fscanf(exp_f, "%h", x_n);
        for( k=0; k<x_n; k=k+1 ) begin
            rdcnt = $fscanf(exp_f, "%h %h %h %h %h %h %h", a0, a1, a2, a3, a4, a5, a6);
            x_st[k]=a0; x_wr[k]=a1; x_b[k]=a2; x_a[k]=a3; x_hv[k]=a4; x_v[k]=a5; x_f[k]=a6;
        end
    end
endtask

task restore_mem(input integer pc);
    integer k;
    begin
        for( k=0; k<32768; k=k+1 ) mem[k] = mem0[k];
        mem[2] = pc[15:0];
    end
endtask

// Transaction recorder. It records every transaction of a run with its
// start time (cen_cnt before the edge that closes the transaction's first
// step); measure() then keeps those that start between the measured sim_ni
// and the next one.
localparam MAXR=64;
integer r_n, r_t[0:MAXR-1], r_st[0:MAXR-1], r_wr[0:MAXR-1], r_b[0:MAXR-1], r_a[0:MAXR-1], r_d[0:MAXR-1];
integer r_ns[0:MAXR-1], r_bc[0:MAXR-1], r_uns[0:MAXR-1];
integer r_st0[0:MAXR-1], r_a0[0:MAXR-1], r_b0[0:MAXR-1];
integer r_e[0:MAXR*NE-1];

function integer ei(input integer k, input integer idx, input integer e);
    ei = (k*MAXT+idx)*NE+e;
endfunction

always @(posedge clk) if( cen && rec ) begin : recorder
    integer s, rw, b;
    rw = rd || wr;
    // edges that end the previous transaction on the step where the next
    // one starts belong to the previous one (its step tr_step)
    if( tr_first && r_n>0 ) begin
        b = (r_n-1)*NE;
        s = tr_step;
        if( !as_on && p_as && r_e[b+E_ASOFF]<0 ) r_e[b+E_ASOFF] = s;
        if( !ds_on && p_ds && r_e[b+E_DSOFF]<0 ) r_e[b+E_DSOFF] = s;
        if( !rw && r_e[b+E_RWON]>=0 && r_e[b+E_RWOFF]<0 ) r_e[b+E_RWOFF] = s;
        if( !rw && !as_on && !ds_on && r_e[b+E_END]<0 ) r_e[b+E_END] = s;
    end
    s  = cur_step;
    if( tr_first && r_n<MAXR ) begin
        r_t[r_n] = cen_cnt;
        r_st[r_n] = st; r_wr[r_n] = wr; r_b[r_n] = bw; r_a[r_n] = addr; r_d[r_n] = dout;
        r_st0[r_n] = st; r_a0[r_n] = addr; r_b0[r_n] = bw;  // values at the AS step
        r_ns[r_n] = ns; r_bc[r_n] = 0; r_uns[r_n] = 0;
        for( b=0; b<NE; b=b+1 ) r_e[r_n*NE+b] = -1;
        r_n = r_n+1;
        p_ds = 0;   // a DS still active from the previous transaction is not this one's
    end
    if( r_n>0 && s<64 ) begin
        b = (r_n-1)*NE;
        if( s>0 ) begin
            if( !as_on && p_as && r_e[b+E_ASOFF]<0 ) r_e[b+E_ASOFF] = s;
            if( !ds_on && p_ds && r_e[b+E_DSOFF]<0 ) r_e[b+E_DSOFF] = s;
            if( !rw && r_e[b+E_RWON]>=0 && r_e[b+E_RWOFF]<0 ) r_e[b+E_RWOFF] = s;
            if( !rw && !as_on && !ds_on && r_e[b+E_END]<0 ) r_e[b+E_END] = s;
        end
        if( ds_on && !p_ds && r_e[b+E_DSON]<0 ) begin
            r_e[b+E_DSON] = s;
            // status, address and data while DS is active
            r_st[r_n-1] = st; r_wr[r_n-1] = wr; r_b[r_n-1] = bw; r_a[r_n-1] = addr; r_d[r_n-1] = dout;
        end
        // rd/wr may stay high between back-to-back transactions: take levels
        if( rw && r_e[b+E_RWON]<0 ) r_e[b+E_RWON] = s;
        if( bcap ) begin
            if( r_e[b+E_BCAP]<0 ) r_e[b+E_BCAP] = s;
            r_bc[r_n-1] = r_bc[r_n-1]+1;
        end
        // status, address, size and N/S stay put from AS until DS ends
        if( r_e[b+E_DSOFF]<0 && (st!==r_st0[r_n-1][3:0] || addr!==r_a0[r_n-1][15:0] || bw!==r_b0[r_n-1][0] || ns!==r_ns[r_n-1][0]) )
            r_uns[r_n-1] = 1;
        if( wr && bw && dout[15:8]!==dout[7:0] && !failed ) begin
            $sformat(why, "byte write %04X: dout %04X is not replicated on both halves", addr, dout);
            failed = 1;
        end
    end
    p_as = as_on; p_ds = ds_on; p_rw = rw;
end

task measure(input integer k);
    integer seen, finished, pc, ni, cc, t0, t1, j, e, i;
    begin
        restore_mem(start);
        inject = k>0;
        wait_k = k<3 ? k : 0;
        wait_mask = k==RUN_PIN5 ? 32'h20 : k==RUN_PIN467 ? 32'hD0 : 0;
        r_n = 0; p_as=0; p_ds=0; p_rw=0; rec = 1;
        cpu_reset;
        steps=0; seen=0; finished=0; last_ni=0;
        t_status[k]=3; t_dt[k]=-1; t_n[k]=0; t_ack[k]=-1;
        t0 = -1; t1 = 1<<30;
        // RESET: the window runs from the release of rst to the first sim_ni
        if( kind==KIND_RESET ) begin t0 = cen_cnt; seen = 1; end
        while( !finished ) begin
            @(posedge clk);
            ni      = `CPU.sim_ni && !last_ni;
            last_ni = `CPU.sim_ni;
            pc      = `CPU.sim_pc;
            cc      = cen_cnt;
            if( cen ) steps = steps+1;
            #1;
            if( ni ) begin
                if( seen==1 && kind!=KIND_NVI ) begin
                    t1 = cc; t_dt[k] = t1-t0; t_status[k] = 0; seen = 2;
                end
                if( pc==meas && seen==0 ) begin
                    t0 = cc; seen = 1;
                end
                if( pc==endpc ) begin
                    if( kind==KIND_NVI && seen==1 ) begin
                        t1 = cc; t_dt[k] = t1-t0; t_status[k] = 0; seen = 2;
                    end
                    finished = 1;
                end
            end
            if( `CPU.sim_halted ) begin
                if( seen!=2 ) t_status[k] = 1;
                finished = 1;
            end
            if( steps>`MAXSTEPS ) begin
                if( seen!=2 ) t_status[k] = 2;
                finished = 1;
            end
        end
        // let the last transaction of the window finish its edges
        repeat(24*`CEN_DIV) @(posedge clk);
        rec = 0; inject = 0; wait_k = 0; wait_mask = 0;
        // keep the transactions of the measured window
        for( i=0; i<r_n; i=i+1 ) if( r_t[i]>=t0 && r_t[i]<t1 && t_n[k]<MAXT && t0>=0 ) begin
            j = k*MAXT+t_n[k];
            t_rel[j] = r_t[i]-t0;
            t_st[j] = r_st[i]; t_wr[j] = r_wr[i]; t_b[j] = r_b[i]; t_a[j] = r_a[i]; t_d[j] = r_d[i];
            t_ns[j] = r_ns[i]; t_bc[j] = r_bc[i]; t_uns[j] = r_uns[i];
            for( e=0; e<NE; e=e+1 ) t_e[ei(k,t_n[k],e)] = r_e[i*NE+e];
            if( r_st[i]==ST_NVIACK && t_ack[k]<0 ) t_ack[k] = t_n[k];
            t_n[k] = t_n[k]+1;
        end
    end
endtask

task fail_msg(input [8*120-1:0] msg);
    begin
        if( !failed ) why = msg;
        failed = 1;
    end
endtask

// checks on the WAIT-off run
task check_base;
    integer j, i, kd, e, v;
    reg [8*120-1:0] m;
    begin
        if( t_n[0]!=x_n ) begin
            $sformat(m, "%0d transactions, expected %0d", t_n[0], x_n);
            fail_msg(m);
        end
        for( j=0; j<t_n[0] && j<x_n; j=j+1 ) begin
            i = j;
            if( (!(x_f[j]&BUS_ANY_ST) && t_st[i]!=x_st[j]) || t_wr[i]!=x_wr[j] || t_b[i]!=x_b[j]
                || (!(x_f[j]&BUS_ANY_ADDR) && t_a[i]!=x_a[j]) ) begin
                $sformat(m, "transaction %0d: st=%h %0s %0s @%04X, expected st=%h %0s %0s @%04X", j,
                    t_st[i][3:0], t_wr[i] ? "wr" : "rd", t_b[i] ? "byte" : "word", t_a[i][15:0],
                    x_st[j][3:0], x_wr[j] ? "wr" : "rd", x_b[j] ? "byte" : "word", x_a[j][15:0]);
                fail_msg(m);
            end
            if( x_hv[j] && x_wr[j] ) begin
                v = x_b[j] ? {x_v[j][7:0], x_v[j][7:0]} : x_v[j];
                if( t_d[i][15:0]!=v[15:0] ) begin
                    $sformat(m, "transaction %0d writes %04X, expected %04X", j, t_d[i][15:0], v[15:0]);
                    fail_msg(m);
                end
            end
            if( t_rel[i]%4!=0 ) begin
                $sformat(m, "transaction %0d starts %0d steps after sim_ni: not on a T-state boundary", j, t_rel[i]);
                fail_msg(m);
            end
            if( (x_f[j]&BUS_ANY_ST) && !(t_st[i][3] && t_st[i]!=4'hE) ) begin
                $sformat(m, "transaction %0d: status %h is not a memory status", j, t_st[i][3:0]);
                fail_msg(m);
            end
            if( t_ns[i]!==1 ) begin
                $sformat(m, "transaction %0d: N/S=%0d, expected 1 (system mode)", j, t_ns[i]);
                fail_msg(m);
            end
            if( t_uns[i] ) begin
                $sformat(m, "transaction %0d: status, address, B/W or N/S change between AS and the end of DS", j);
                fail_msg(m);
            end
            if( t_bc[i]!=(t_st[i]==ST_NVIACK ? 0 : 1) ) begin
                $sformat(m, "transaction %0d: bcap high for %0d steps, expected %0d", j, t_bc[i], t_st[i]==ST_NVIACK ? 0 : 1);
                fail_msg(m);
            end
            check_edges(0, j);
        end
    end
endtask

// NVI entry: the acknowledge lasts at least 40 steps (T1 T2 5xTWA T3 T4 T5)
task check_nvi;
    integer a, n;
    reg [8*120-1:0] m;
    begin
        a = t_ack[0];
        if( a<0 ) fail_msg("no NVI acknowledge (status 0110)");
        else if( a+1>=t_n[0] ) fail_msg("nothing follows the acknowledge");
        else begin
            n = t_rel[a+1]-t_rel[a];
            if( n<40 ) begin
                $sformat(m, "the acknowledge lasts %0d steps, expected at least 40", n);
                fail_msg(m);
            end
            $display("  info  %0s: acknowledge %0d steps, NVI entry %0d steps (%0d T) from the measured sim_ni to the handler",
                name, n, t_dt[0], t_dt[0]/4);
        end
    end
endtask

// Zilog windows (refman Fig. 9-3; T1 = steps 0-3, T2 = 4-7, T3 = 8-11,
// the clock falls at step 2 of each T-state) and consistency per kind
task check_edges(input integer k, input integer j);
    integer kd, e, w, len, as_off, ds_on, ds_off, rw_on, rw_off, en;
    reg [8*120-1:0] m;
    begin
        as_off = t_e[ei(k,j,E_ASOFF)]; ds_on = t_e[ei(k,j,E_DSON)]; ds_off = t_e[ei(k,j,E_DSOFF)];
        rw_on = t_e[ei(k,j,E_RWON)]; rw_off = t_e[ei(k,j,E_RWOFF)]; en = t_e[ei(k,j,E_END)];
        kd = t_st[k*MAXT+j]==ST_NVIACK ? 2 : t_wr[k*MAXT+j] ? 1 : 0;
        w  = kd==2 ? 20 : 0; // the acknowledge has 5 automatic wait states
        len = kd==2 ? 40 : 12; // transaction length per kind (ack: T1 T2 5xTWA T3 T4 T5)
        if( t_e[ei(k,j,E_BCAP)]!=(kd==2 ? t_e[ei(k,j,E_BCAP)] : CAPTURE) ) begin
            $sformat(m, "transaction %0d: bcap at step %0d, expected %0d", j, t_e[ei(k,j,E_BCAP)], CAPTURE);
            fail_msg(m);
        end
        if( as_off!=`BUS_ASOFF ) begin
            $sformat(m, "transaction %0d: AS inactive at step %0d, expected %0d", j, as_off, `BUS_ASOFF);
            fail_msg(m);
        end
        if( kd==2 && (ds_on<`BUS_ACK_DSON-2 || ds_on>`BUS_ACK_DSON+2 || ds_off<`BUS_ACK_DSOFF-2 || ds_off>`BUS_ACK_DSOFF+2) ) begin
            $sformat(m, "transaction %0d: acknowledge DS %0d-%0d, expected about %0d-%0d", j, ds_on, ds_off, `BUS_ACK_DSON, `BUS_ACK_DSOFF);
            fail_msg(m);
        end
        if( kd==0 && (ds_on!=`BUS_RD_DSON || ds_off!=`BUS_DSOFF) ) begin
            $sformat(m, "transaction %0d: read DS %0d-%0d, expected %0d-%0d", j, ds_on, ds_off, `BUS_RD_DSON, `BUS_DSOFF);
            fail_msg(m);
        end
        if( kd==1 && (ds_on!=`BUS_WR_DSON || ds_off!=`BUS_DSOFF) ) begin
            $sformat(m, "transaction %0d: write DS %0d-%0d, expected %0d-%0d", j, ds_on, ds_off, `BUS_WR_DSON, `BUS_DSOFF);
            fail_msg(m);
        end
        // the acknowledge keeps rd and wr low (contract); boards decode st and ds
        if( kd==2 && rw_on>=0 ) begin
            $sformat(m, "transaction %0d: rd or wr high during the NVI acknowledge (step %0d)", j, rw_on);
            fail_msg(m);
        end
        // rw_off and the idle step are -1 when the next transaction follows at once
        if( kd!=2 && (rw_on<0 || rw_on>ds_on || (rw_off>=0 && (rw_off<ds_off || rw_off>len))) ) begin
            $sformat(m, "transaction %0d: rd/wr (%0d-%0d) does not cover DS (%0d-%0d)", j, rw_on, rw_off, ds_on, ds_off);
            fail_msg(m);
        end
        if( en>len ) begin
            $sformat(m, "transaction %0d: the bus is busy until step %0d, expected at most %0d", j, en, len);
            fail_msg(m);
        end
        if( !ref_set[kd] ) begin
            ref_set[kd] = 1;
            for( e=0; e<NE; e=e+1 ) ref_e[kd*NE+e] = t_e[ei(k,j,e)];
            $display("  edges %0s: AS off %0d, DS %0d-%0d, rd/wr %0d-%0d, idle at %0d (steps from AS active)",
                kd==0 ? "read " : kd==1 ? "write" : "ack  ", as_off, ds_on, ds_off, rw_on, rw_off, en);
        end else begin
            for( e=0; e<=E_RWON; e=e+1 ) if( ref_e[kd*NE+e]!=t_e[ei(k,j,e)] ) begin
                $sformat(m, "transaction %0d: edge %0d at step %0d, other %0s transactions have it at %0d", j, e,
                    t_e[ei(k,j,e)], kd==0 ? "read" : kd==1 ? "write" : "ack", ref_e[kd*NE+e]);
                fail_msg(m);
            end
        end
    end
endtask

// checks on a WAIT run against the WAIT-off run
task check_wait(input integer k);
    integer j, e, b, x;
    reg [8*120-1:0] m;
    begin
        if( t_status[k]!=0 ) begin
            $sformat(m, "with WAIT=%0d T the measured instruction did not complete", k);
            fail_msg(m);
        end else begin
            if( t_n[k]!=t_n[0] ) begin
                $sformat(m, "with WAIT=%0d T: %0d transactions, %0d without WAIT", k, t_n[k], t_n[0]);
                fail_msg(m);
            end
            if( t_dt[k]!=t_dt[0]+4*k*t_n[0] ) begin
                $sformat(m, "with WAIT=%0d T the instruction takes %0d steps, expected %0d", k, t_dt[k], t_dt[0]+4*k*t_n[0]);
                fail_msg(m);
            end
            for( j=0; j<t_n[k] && j<t_n[0]; j=j+1 ) begin
                if( t_st[k*MAXT+j]!=t_st[j] || t_wr[k*MAXT+j]!=t_wr[j] || t_b[k*MAXT+j]!=t_b[j] || t_a[k*MAXT+j]!=t_a[j]
                    || (t_wr[j] && t_d[k*MAXT+j]!=t_d[j]) ) begin
                    $sformat(m, "with WAIT=%0d T transaction %0d changes", k, j);
                    fail_msg(m);
                end
                if( t_rel[k*MAXT+j]!=t_rel[j]+4*k*j ) begin
                    $sformat(m, "with WAIT=%0d T transaction %0d starts at %0d, expected %0d", k, j, t_rel[k*MAXT+j], t_rel[j]+4*k*j);
                    fail_msg(m);
                end
                for( e=0; e<NE; e=e+1 ) begin
                    b = t_e[ei(0,j,e)]; x = t_e[ei(k,j,e)];
                    if( b<0 ) begin
                        if( x>=0 ) fail_msg("an edge appears only with WAIT");
                    end else if( b<4 ) begin
                        if( x!=b ) begin
                            $sformat(m, "with WAIT=%0d T, transaction %0d edge %0d moves from step %0d to %0d (T1)", k, j, e, b, x);
                            fail_msg(m);
                        end
                    end else if( b>=8 || e==E_END ) begin
                        if( x!=b+4*k ) begin
                            $sformat(m, "with WAIT=%0d T, transaction %0d edge %0d at step %0d, expected %0d", k, j, e, x, b+4*k);
                            fail_msg(m);
                        end
                    end else if( x!=b && x!=b+4*k ) begin
                        $sformat(m, "with WAIT=%0d T, transaction %0d edge %0d at step %0d, expected %0d or %0d", k, j, e, x, b, b+4*k);
                        fail_msg(m);
                    end
                end
            end
        end
    end
endtask

// WAIT high only at step 5 adds one T-state per transaction; WAIT high
// only at steps 4, 6 and 7 adds nothing
task check_pins;
    integer j;
    reg [8*120-1:0] m;
    begin
        measure(RUN_PIN5);
        if( t_status[RUN_PIN5]!=0 || t_n[RUN_PIN5]!=t_n[0] || t_dt[RUN_PIN5]!=t_dt[0]+4*t_n[0] ) begin
            $sformat(m, "WAIT only at step 5: %0d steps, expected %0d", t_dt[RUN_PIN5], t_dt[0]+4*t_n[0]);
            fail_msg(m);
        end
        measure(RUN_PIN467);
        if( t_status[RUN_PIN467]!=0 || t_n[RUN_PIN467]!=t_n[0] || t_dt[RUN_PIN467]!=t_dt[0] ) begin
            $sformat(m, "WAIT only at steps 4, 6, 7: %0d steps, expected %0d (no wait state)", t_dt[RUN_PIN467], t_dt[0]);
            fail_msg(m);
        end else for( j=0; j<t_n[0]; j=j+1 ) if( t_rel[RUN_PIN467*MAXT+j]!=t_rel[j] )
            fail_msg("WAIT only at steps 4, 6, 7 moves a transaction");
    end
endtask

task run_entry;
    integer k;
    begin
        failed = 0; why = "";
        measure(0);
        if( t_status[0]!=0 ) begin
            fail_msg(t_status[0]==1 ? "halted" : t_status[0]==2 ? "timeout" : "the measured instruction did not complete");
        end else begin
            check_base;
            if( kind==KIND_NVI ) check_nvi;
            if( kind==KIND_NORMAL ) begin
                for( k=1; k<3; k=k+1 ) begin
                    measure(k);
                    check_wait(k);
                end
                check_pins;
            end
        end
        if( todo ) begin
            if( failed ) begin n_todo=n_todo+1; $display("  todo  %0s: %0s", name, why); end
            else begin n_xok=n_xok+1; $display("  XOK   %0s (marked todo, but passes)", name); end
        end else begin
            if( failed ) begin n_fail=n_fail+1; $display("  FAIL  %0s: %0s", name, why); end
            else begin n_ok=n_ok+1; $display("  ok    %0s", name); end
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
