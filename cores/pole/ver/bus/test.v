/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Unit bench of jtpole_sub + jtpole_bus: two Z8002 with their ROMs, the
// three shared video RAMs, the VHP/RVP registers and a behavioural Z80 on
// the bus. See cores/pole/doc/bus.md. Plusargs:
//   +test=<ram1|ram2|share|wait1|wait2|nvi|nvipriv|ic25|boot>
//   +rom1=<hex> +rom2=<hex>   16-bit words, D15-8 is the even byte
//   +romlat=<n>               ROM latency in clk (default 16)
//   +frames=<n>               time-out

`timescale 1ns/1ps

module test;

reg         clk=0, rst=1;
reg  [ 2:0] mc=0;
reg         pxl2_cen=0, pxl_cen=0, zcen=0;
reg  [ 3:0] zc=0;
reg  [ 8:0] hdump=0, vdump=0;
wire        lvbl = vdump>=16 && vdump<240;
reg         resa=0, resb=0, ic25=0, pp2=0;

always #10.17 clk = ~clk;   // 49.152 MHz

always @(posedge clk) begin
    mc       <= mc + 3'd1;
    pxl2_cen <= mc[1:0]==3;
    pxl_cen  <= mc==7;
    zc       <= zc + 4'd1;
    zcen     <= zc==15;
    if( pxl_cen ) begin
        hdump <= hdump==383 ? 9'd0 : hdump + 9'd1;
        if( hdump==383 ) vdump <= vdump==263 ? 9'd0 : vdump + 9'd1;
    end
end

// ---------------------------------------------------------------------
// DUT
wire [15:0] s1_addr, s1_dout, s1_din, s2_addr, s2_dout, s2_din;
wire [14:1] rom1_addr, rom2_addr;
wire [15:0] rom1_data, rom2_data;
wire [ 3:0] s1_st, s2_st;
wire        s1_rd, s1_wr, s1_bw, s1_as, s1_ds, s1_wait,
            s2_rd, s2_wr, s2_bw, s2_as, s2_ds, s2_wait,
            rom1_cs, rom2_cs, rom1_ok, rom2_ok;
reg  [15:0] z_addr=0;
reg  [ 7:0] z_dout=0;
reg         z_cs=0, z_rnw=1;
wire [ 7:0] z_din;
wire        z_wait_n;
wire [11:1] oram_addr, rvram_addr, vvram_addr;
wire [15:0] oram_din, rvram_din, vvram_din;
wire [ 1:0] oram_we, rvram_we, vvram_we;
reg  [15:0] oram_dout=0, rvram_dout=0, vvram_dout=0;
wire [ 9:0] vhp;
wire [11:0] rvp;
wire        chacl;
wire [ 7:0] st_sub, st_bus, ioctl_din;

jtpole_sub u_sub(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .hdump      ( hdump     ),
    .lvbl       ( lvbl      ),
    .dip_pause  ( 1'b1      ),
    .resa       ( resa      ),
    .resb       ( resb      ),
    .stick      ( 16'h8000  ),
    .pp2        ( pp2       ),
    .ic25       ( ic25      ),
    .rom1_addr  ( rom1_addr ),
    .rom1_cs    ( rom1_cs   ),
    .rom1_ok    ( rom1_ok   ),
    .rom1_data  ( rom1_data ),
    .s1_addr    ( s1_addr   ),
    .s1_dout    ( s1_dout   ),
    .s1_rd      ( s1_rd     ),
    .s1_wr      ( s1_wr     ),
    .s1_bw      ( s1_bw     ),
    .s1_as      ( s1_as     ),
    .s1_ds      ( s1_ds     ),
    .s1_st      ( s1_st     ),
    .s1_din     ( s1_din    ),
    .s1_wait    ( s1_wait   ),
    .rom2_addr  ( rom2_addr ),
    .rom2_cs    ( rom2_cs   ),
    .rom2_ok    ( rom2_ok   ),
    .rom2_data  ( rom2_data ),
    .s2_addr    ( s2_addr   ),
    .s2_dout    ( s2_dout   ),
    .s2_rd      ( s2_rd     ),
    .s2_wr      ( s2_wr     ),
    .s2_bw      ( s2_bw     ),
    .s2_as      ( s2_as     ),
    .s2_ds      ( s2_ds     ),
    .s2_st      ( s2_st     ),
    .s2_din     ( s2_din    ),
    .s2_wait    ( s2_wait   ),
    .debug_bus  ( 8'd0      ),
    .st_dout    ( st_sub    )
);

jtpole_bus u_bus(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    .s1_addr    ( s1_addr   ),
    .s1_dout    ( s1_dout   ),
    .s1_rd      ( s1_rd     ),
    .s1_wr      ( s1_wr     ),
    .s1_bw      ( s1_bw     ),
    .s1_as      ( s1_as     ),
    .s1_ds      ( s1_ds     ),
    .s1_st      ( s1_st     ),
    .s1_din     ( s1_din    ),
    .s1_wait    ( s1_wait   ),
    .s2_addr    ( s2_addr   ),
    .s2_dout    ( s2_dout   ),
    .s2_rd      ( s2_rd     ),
    .s2_wr      ( s2_wr     ),
    .s2_bw      ( s2_bw     ),
    .s2_as      ( s2_as     ),
    .s2_ds      ( s2_ds     ),
    .s2_st      ( s2_st     ),
    .s2_din     ( s2_din    ),
    .s2_wait    ( s2_wait   ),
    .z_addr     ( z_addr    ),
    .z_dout     ( z_dout    ),
    .z_cs       ( z_cs      ),
    .z_rnw      ( z_rnw     ),
    .z_din      ( z_din     ),
    .z_wait_n   ( z_wait_n  ),
    .chacl_we   ( 1'b0      ),
    .oram_addr  ( oram_addr ),
    .oram_din   ( oram_din  ),
    .oram_we    ( oram_we   ),
    .oram_dout  ( oram_dout ),
    .rvram_addr ( rvram_addr),
    .rvram_din  ( rvram_din ),
    .rvram_we   ( rvram_we  ),
    .rvram_dout ( rvram_dout),
    .vvram_addr ( vvram_addr),
    .vvram_din  ( vvram_din ),
    .vvram_we   ( vvram_we  ),
    .vvram_dout ( vvram_dout),
    .vdec_addr  (           ),
    .vdec0_data ( 8'd0      ),
    .vdec1_data ( 8'd0      ),
    .vhp        ( vhp       ),
    .rvp        ( rvp       ),
    .chacl      ( chacl     ),
    .ioctl_addr ( 3'd0      ),
    .ioctl_din  ( ioctl_din ),
    .debug_bus  ( 8'd0      ),
    .st_dout    ( st_bus    )
);

// ---------------------------------------------------------------------
// ROMs with a fixed latency: ok goes high romlat clocks after the address
// settles (SDRAM-like)
reg [15:0] rom1[0:16383], rom2[0:16383];
reg [14:1] r1_al=0, r2_al=0;
integer    r1_cnt=0, r2_cnt=0, romlat=16;

assign rom1_data = rom1[rom1_addr];
assign rom2_data = rom2[rom2_addr];
assign rom1_ok   = rom1_cs && rom1_addr==r1_al && r1_cnt>=romlat;
assign rom2_ok   = rom2_cs && rom2_addr==r2_al && r2_cnt>=romlat;

always @(posedge clk) begin
    r1_al <= rom1_addr;
    r2_al <= rom2_addr;
    if( !rom1_cs || rom1_addr!=r1_al ) r1_cnt <= 0; else if( r1_cnt<1000 ) r1_cnt <= r1_cnt+1;
    if( !rom2_cs || rom2_addr!=r2_al ) r2_cnt <= 0; else if( r2_cnt<1000 ) r2_cnt <= r2_cnt+1;
end

// Video RAMs, CPU port: registered read, byte write enables
reg [15:0] oram[0:2047], rvram[0:2047], vvram[0:2047];

// Board 2H (sheets 8A, 11A, 12A): CPU accesses only while 2H=0
always @(posedge clk) if( |{oram_we, rvram_we, vvram_we} && hdump[1] ) begin
    errors = errors + 1;
    $display("ERROR: RAM written while 2H=1 (video half) at %t", $time);
end

always @(posedge clk) begin
    if( oram_we[0]  ) oram [oram_addr ][ 7:0] <= oram_din [ 7:0];
    if( oram_we[1]  ) oram [oram_addr ][15:8] <= oram_din [15:8];
    if( rvram_we[0] ) rvram[rvram_addr][ 7:0] <= rvram_din[ 7:0];
    if( rvram_we[1] ) rvram[rvram_addr][15:8] <= rvram_din[15:8];
    if( vvram_we[0] ) vvram[vvram_addr][ 7:0] <= vvram_din[ 7:0];
    if( vvram_we[1] ) vvram[vvram_addr][15:8] <= vvram_din[15:8];
    oram_dout  <= oram [oram_addr ];
    rvram_dout <= rvram[rvram_addr];
    vvram_dout <= vvram[vvram_addr];
end

// ---------------------------------------------------------------------
// Observation
integer tcnt=0, frame=0, errors=0;
reg     lvbl_l=1;
wire    vb_edge = lvbl_l & ~lvbl;

always @(posedge clk) begin
    lvbl_l <= lvbl;
    if( u_bus.tend ) tcnt <= tcnt + 1;
    if( vb_edge ) frame <= frame + 1;
end

// Mailbox writes (F400-F40F), logged with the T-state count
reg        ds1_l=0, ds2_l=0;
reg [15:0] mb_res[1:2], mb_cnt[1:2], mb_mark[1:2], mb_info[1:2];
integer    mark_t[1:2][0:15];
integer    mark_n[1:2];
integer    nvi_frame[1:2][0:31];
integer    nvi_n[1:2];

task mbox(input integer cpu, input [15:0] a, input [15:0] d);
    begin
        $display("MBOX sub%0d %04X <- %04X  T=%0d frame %0d", cpu, a, d, tcnt, frame);
        case( a[3:0] )
            4'h0: mb_res[cpu]  = d;
            4'h2: mb_info[cpu] = d;
            4'h4: begin
                mb_mark[cpu] = d;
                if( d<16 ) mark_t[cpu][d[3:0]] = tcnt;
            end
            4'h6: mb_cnt[cpu]  = d;
            default:;
        endcase
    end
endtask

always @(posedge clk) begin
    ds1_l <= s1_ds;
    ds2_l <= s2_ds;
    if( s1_ds && !ds1_l && s1_wr && s1_addr[15:4]==12'hF40 ) mbox(1, s1_addr, s1_dout);
    if( s2_ds && !ds2_l && s2_wr && s2_addr[15:4]==12'hF40 ) mbox(2, s2_addr, s2_dout);
end

// NVI entries per frame
always @(posedge clk) begin
    if( u_sub.sint1 ) begin
        if( nvi_n[1]<32 ) nvi_frame[1][nvi_n[1]] = frame;
        nvi_n[1] = nvi_n[1] + 1;
    end
    if( u_sub.sint2 ) begin
        if( nvi_n[2]<32 ) nvi_frame[2][nvi_n[2]] = frame;
        nvi_n[2] = nvi_n[2] + 1;
    end
end

// Shadow memory in bus order: every shared Z8002 read must return the last
// value written by any master; checked at the CPU data capture step
reg  [15:0] shadow[0:8191];
reg         shadow_on=0;
integer     shadow_err=0, shadow_rd=0, shadow_wr=0;
wire        cap1 = u_sub.u_dual.u_core0.bcap & u_sub.u_dual.cen_cpu0;
wire        cap2 = u_sub.u_dual.u_core1.bcap & u_sub.u_dual.cen_cpu1;

task shadow_chk(input integer cpu, input [15:0] a, input rd, input wr, input bw,
                input [15:0] din, input [15:0] dout);
    reg [12:0] idx;
    reg [15:0] exp;
    begin
        if( a[15] && a[14:12]<=3'd2 ) begin
            idx = { a[13:12], a[11:1] };
            exp = shadow[idx];
            if( rd ) begin
                shadow_rd = shadow_rd + 1;
                if( bw ? (a[0] ? din[7:0]!=exp[7:0] : din[15:8]!=exp[15:8]) : din!=exp ) begin
                    shadow_err = shadow_err + 1;
                    if( shadow_err<10 ) $display("ERROR: sub%0d read %04X = %04X, expected %04X (T=%0d)",
                        cpu, a, din, exp, tcnt);
                end
            end
            if( wr ) begin
                shadow_wr = shadow_wr + 1;
                if( !bw || !a[0] ) shadow[idx][15:8] = dout[15:8];
                if( !bw ||  a[0] ) shadow[idx][ 7:0] = dout[ 7:0];
            end
        end
    end
endtask

always @(posedge clk) if( shadow_on ) begin
    if( cap1 ) shadow_chk(1, s1_addr, s1_rd, s1_wr, s1_bw, s1_din, s1_dout);
    if( cap2 ) shadow_chk(2, s2_addr, s2_rd, s2_wr, s2_bw, s2_din, s2_dout);
    if( u_bus.tend && u_bus.accz && z_addr[12:11]!=2'b11 ) begin
        if( !z_rnw ) shadow[{1'b0,z_addr[12:0]}][7:0] = z_dout;
        else if( z_din!=shadow[{1'b0,z_addr[12:0]}][7:0] ) begin
            shadow_err = shadow_err + 1;
            if( shadow_err<10 ) $display("ERROR: Z80 read %04X = %02X, expected %02X",
                z_addr, z_din, shadow[{1'b0,z_addr[12:0]}][7:0]);
        end
    end
end

// ---------------------------------------------------------------------
// Behavioural Z80 at 1H (zcen): T1 sets the bus, WAIT sampled in T2 and in
// each TW, data taken at the end of T3
task zwait; begin @(posedge clk); while( !zcen ) @(posedge clk); end endtask

// The stub is faster than a real Z80 on purpose: after T2 it watches WAIT
// on every clock and ends the cycle one clock after WAIT goes high, as a Z80
// running on recovered (early) clock enables would
task zacc(input [15:0] a, input [7:0] d, input wr, output [7:0] q);
    begin
        zwait;                          // T1
        z_addr <= a; z_dout <= d; z_rnw <= ~wr; z_cs <= 1;
        zwait;                          // T2
        while( !z_wait_n ) @(posedge clk);
        @(posedge clk);
        q = z_din;
        z_cs <= 0;
        zwait;                          // gap (next opcode fetch)
    end
endtask

task zwr(input [15:0] a, input [7:0] d); reg [7:0] q; begin zacc(a,d,1,q); end endtask
task zrd(input [15:0] a, output [7:0] q); begin zacc(a,8'd0,0,q); end endtask

reg z_stop=0;
integer z_err=0, z_loops=0;

task z_stress;
    reg [7:0] q, v;
    integer i;
    begin
        while( !z_stop ) begin
            for( i=0; i<256 && !z_stop; i=i+1 ) begin
                v = i[7:0] ^ z_loops[7:0] ^ 8'h5A;
                zwr(16'h4000+i[15:0], v);           // own words: oram 000-0FF
                zrd(16'h4000+i[15:0], q);
                if( q!=v ) begin
                    z_err = z_err + 1;
                    if( z_err<10 ) $display("ERROR: Z80 own word %04X = %02X, expected %02X", 16'h4000+i, q, v);
                end
                zwr(16'h4400+i[15:0], v);           // the words the Z8002 also use
                zrd(16'h4400+i[15:0], q);
            end
            z_loops = z_loops + 1;
        end
    end
endtask

// ---------------------------------------------------------------------
reg [8*16-1:0] tname;
reg [8*256-1:0] fname;
integer maxframes=100, k, j;
reg     done1, done2;

task load_roms;
    begin
        for( k=0; k<16384; k=k+1 ) begin rom1[k]=16'hffff; rom2[k]=16'hffff; end
        if( $value$plusargs("rom1=%s", fname) ) $readmemh(fname, rom1);
        if( $value$plusargs("rom2=%s", fname) ) $readmemh(fname, rom2);
    end
endtask

task finish_test;
    begin
        $display("frames %0d, T-states %0d", frame, tcnt);
        if( errors==0 ) $display("PASS %0s", tname); else $display("FAIL %0s (%0d errors)", tname, errors);
        $finish;
    end
endtask

task wait_result(input chk1, input chk2);
    begin
        done1 = !chk1; done2 = !chk2;
        while( !(done1 && done2) && frame<maxframes ) begin
            @(posedge clk);
            if( chk1 && mb_res[1]!=0 ) done1 = 1;
            if( chk2 && mb_res[2]!=0 ) done2 = 1;
        end
        if( chk1 && mb_res[1]!=16'h600D ) begin
            errors = errors + 1;
            $display("ERROR: sub1 result %04X info %04X", mb_res[1], mb_info[1]);
        end
        if( chk2 && mb_res[2]!=16'h600D ) begin
            errors = errors + 1;
            $display("ERROR: sub2 result %04X info %04X", mb_res[2], mb_info[2]);
        end
    end
endtask

task check_ram_vs_shadow;
    reg [15:0] m;
    begin
        for( k=0; k<6144; k=k+1 ) begin
            m = k<2048 ? oram[k] : k<4096 ? rvram[k-2048] : vvram[k-4096];
            if( m!==shadow[k] ) begin
                errors = errors + 1;
                if( errors<10 ) $display("ERROR: RAM word %0d = %04X, shadow %04X", k, m, shadow[k]);
            end
        end
    end
endtask

// T-states between two markers of one CPU
function integer mt(input integer cpu, input integer a, input integer b);
    mt = mark_t[cpu][b] - mark_t[cpu][a];
endfunction

// The markers are shared-bus writes too; the ROM loop (18 clocks, no waits)
// gives the overhead of the timing (marker store, loop set-up)
integer ovh, wrd_e, wrd_o, wwr_o, wwr_e, wrd2;
task wait_report(input integer cpu);
    integer d1, d2, d3, d4, d5, d6, d7;
    begin
        d1 = mt(cpu,1,2); d2 = mt(cpu,2,3); d3 = mt(cpu,3,4); d4 = mt(cpu,4,5);
        d5 = mt(cpu,5,6); d6 = mt(cpu,6,7); d7 = mt(cpu,7,8);
        ovh   = d2 - 18*256;
        wrd_e = d1 - d2;
        wrd_o = d3 - d4;
        wwr_o = d5 - 19*256 - ovh;
        wwr_e = d6 - 22*256 - ovh;
        wrd2  = d7 - 25*256 - ovh;
        $display("sub%0d loop T-states for 256 iterations: rd even %0d, ROM even %0d, rd odd %0d, ROM odd %0d, wr odd %0d, wr even %0d, 2x rd %0d (timing overhead %0d)",
            cpu, d1, d2, d3, d4, d5, d6, d7, ovh);
        $display("sub%0d wait states measured (model A prediction): rd even loop %0d/256 (0), rd odd loop %0d/256 (256), wr odd loop %0d/256 (256), wr even loop %0d/256 (0), 2 rd odd loop %0d/512 (256)",
            cpu, wrd_e, wrd_o, wwr_o, wwr_e, wrd2);
    end
endtask

initial begin
    for( k=0; k<2048; k=k+1 ) begin oram[k]=0; rvram[k]=0; vvram[k]=0; end
    for( k=0; k<8192; k=k+1 ) shadow[k]=0;
    for( k=1; k<=2; k=k+1 ) begin
        mb_res[k]=0; mb_cnt[k]=0; mb_mark[k]=0; mb_info[k]=0; mark_n[k]=0; nvi_n[k]=0;
        for( j=0; j<16; j=j+1 ) mark_t[k][j]=0;
    end
    tname = "ram1";
    void'($value$plusargs("test=%s", tname));
    void'($value$plusargs("romlat=%d", romlat));
    void'($value$plusargs("frames=%d", maxframes));
    if( $value$plusargs("ic25=%d", k) ) begin ic25 = k!=0; pp2 = k!=0; end
    load_roms;
    $display("test %0s, ROM latency %0d clk", tname, romlat);
    repeat(40) @(posedge clk);
    rst = 0;
    repeat(100) @(posedge clk);
    case( tname )
        "ram1": begin resb=1; wait_result(1,0); end
        "ram2": begin resa=1; wait_result(0,1); end
        "wait1": begin
            resb=1; wait_result(1,0);
            wait_report(1);
            // model A, one CPU: even loop 0 waits, odd loop 1 wait per access
            if( wrd_e<-2 || wrd_e>2 ) begin errors=errors+1; $display("ERROR: even read loop"); end
            if( wrd_o<254 || wrd_o>258 ) begin errors=errors+1; $display("ERROR: odd read loop"); end
            if( wwr_o<254 || wwr_o>258 ) begin errors=errors+1; $display("ERROR: odd write loop"); end
            if( wwr_e<-2 || wwr_e>2 ) begin errors=errors+1; $display("ERROR: even write loop"); end
            if( wrd2<254 || wrd2>258 ) begin errors=errors+1; $display("ERROR: two-read loop"); end
        end
        "wait2": begin
            // collision: both CPUs leave reset together and run the same
            // program, so their first shared access asks for the same slot.
            // sub2 wins (0 waits), sub1 loses it and waits 2 more T-states;
            // after that they stay 2 T-states apart and never meet again
            resb=1; resa=1; wait_result(1,1);
            wait_report(1);
            k = wrd_e; j = wrd_o;
            wait_report(2);
            $display("collision: sub1 marker 1 is %0d T-states after sub2's (expected 2)", mark_t[1][1]-mark_t[2][1]);
            if( mark_t[1][1]-mark_t[2][1]!=2 ) begin errors=errors+1; $display("ERROR: priority or exclusion is wrong"); end
            if( k!=wrd_e || j!=wrd_o || wrd_e<-2 || wrd_e>2 || wrd_o<254 || wrd_o>258 ) begin
                errors=errors+1; $display("ERROR: wait states with two CPUs differ from the one-CPU prediction");
            end
        end
        "nvipriv": begin
            // sub1 enables its NVI latch, sub2 keeps its own latch at 0 with
            // NVIE set in the FCW: sub2 must never be interrupted
            resb=1; resa=1; wait_result(1,0);
            $display("NVI taken: sub1 %0d, sub2 %0d (expected 0)", nvi_n[1], nvi_n[2]);
            if( nvi_n[2]!=0 ) begin errors=errors+1; $display("ERROR: the NVI enable of sub1 reached sub2"); end
            if( nvi_n[1]<12 ) begin errors=errors+1; $display("ERROR: sub1 did not take its NVIs"); end
        end
        "share": begin
            shadow_on = 1;
            resb=1; resa=1;
            fork
                z_stress;
                begin wait_result(1,1); z_stop=1; end
            join
            repeat(100) @(posedge clk);
            $display("shadow checks: %0d reads, %0d writes, %0d errors; Z80 loops %0d, own-word errors %0d",
                shadow_rd, shadow_wr, shadow_err, z_loops, z_err);
            errors = errors + shadow_err + z_err;
            check_ram_vs_shadow;
        end
        "nvi": begin
            resb=1; resa=1; wait_result(1,1);
            for( k=1; k<=2; k=k+1 ) begin
                $write("sub%0d NVI frames:", k);
                for( j=0; j<nvi_n[k] && j<32; j=j+1 ) $write(" %0d", nvi_frame[k][j]);
                $write("\n");
            end
            // first 8: one per frame. Then sub1 every other frame, sub2 every frame
            for( k=1; k<=2; k=k+1 ) for( j=1; j<8; j=j+1 )
                if( nvi_frame[k][j]-nvi_frame[k][j-1]!=1 ) begin
                    errors=errors+1; $display("ERROR: sub%0d NVI %0d not one frame after the previous one", k, j);
                end
            for( j=9; j<12; j=j+1 ) begin
                if( nvi_frame[1][j]-nvi_frame[1][j-1]!=2 ) begin
                    errors=errors+1; $display("ERROR: sub1 long handler %0d did not lose exactly one frame", j);
                end
                if( nvi_frame[2][j]-nvi_frame[2][j-1]!=1 ) begin
                    errors=errors+1; $display("ERROR: sub2 short handler %0d lost a frame", j);
                end
            end
        end
        "ic25": begin resb=1; wait_result(1,0); end
        "boot": boot_test;
        default: begin $display("Unknown test %0s", tname); errors=1; end
    endcase
    finish_test;
end

// Real ROMs: the Z80 side of the boot handshake (Z80 0e79-0eb8, usage study)
reg seen1=0, seen2=0;
always @(posedge clk) begin
    if( u_sub.sni1 && (u_sub.spc1==16'h0006 || u_sub.spc1==16'h0008) ) seen1 <= 1;
    if( u_sub.sni2 && (u_sub.spc2==16'h0006 || u_sub.spc2==16'h0008) ) seen2 <= 1;  // PP2 sub2: 0008
end

task z_handshake(input which, output [7:0] st);
    reg [7:0] q;
    integer n;
    begin
        zwr(16'h4048, 8'd1);
        if( which ) resa = 1; else resb = 1;
        n = 0;
        q = 1;
        while( q!=0 && frame<maxframes ) begin
            zrd(16'h4048, q);
            n = n + 1;
        end
        zrd(16'h4049, st);
        $display("Z80: sub%0d cleared 8090 after %0d polls (frame %0d), 8092 low byte = %02X",
            which ? 2 : 1, n, frame, st);
    end
endtask

task boot_test;
    reg [7:0] st1, st2;
    integer f0;
    begin
        z_handshake(0, st1);
        z_handshake(1, st2);
        zwr(16'h4007, 8'd0);
        zwr(16'h404A, 8'd1);
        if( st1!=0 || st2!=0 ) begin errors=errors+1; $display("ERROR: ROM/RAM test failed"); end
        while( !(seen1 && seen2) && frame<maxframes ) @(posedge clk);
        if( !(seen1 && seen2) ) begin errors=errors+1; $display("ERROR: 0006 not reached"); end
        else $display("both CPUs at 0006 (PP2 sub2: 0008) (frame %0d)", frame);
        f0 = frame;
        nvi_n[1]=0; nvi_n[2]=0;
        while( frame<f0+12 && frame<maxframes ) @(posedge clk);
        $display("NVI in %0d frames: sub1 %0d sub2 %0d; enables %0d %0d",
            frame-f0, nvi_n[1], nvi_n[2], u_sub.nvien1, u_sub.nvien2);
        if( nvi_n[1]<10 || nvi_n[2]<10 ) begin errors=errors+1; $display("ERROR: NVI not taken every frame"); end
    end
endtask

endmodule
