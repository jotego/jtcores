/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// The two Z8002 (sheets 5A, 5B). Index 1 is MAME sub1, index 2 is sub2. See doc/cpu.md

module jtpole_sub(
    input             rst,
    input             clk,
    input             pxl2_cen,     // 12.288 MHz: one microcode step, 4 per CPU clock
    input      [ 8:0] hdump,        // CCK is 1H (hdump[0])
    input             lvbl,         // NVI is set on the rising edge of VBLANK
    input             dip_pause,    // active low
    input             resa,         // low holds sub2 in reset
    input             resb,         // low holds sub1 in reset
    input             pp2,
    input             ic25,         // IC25 multiplier on sub1 4000-5FFF
    input      [15:0] stick,        // read by sub1 at 7FFE (jtpole_stick, not on the PCB)
    // sub1, Microprocessor B (sheet 5B)
    output     [14:1] rom1_addr,
    output            rom1_cs,
    input             rom1_ok,
    input      [15:0] rom1_data,
    output     [15:0] s1_addr,
    output     [15:0] s1_dout,
    output            s1_rd,
    output            s1_wr,
    output            s1_bw,
    output            s1_as,
    output            s1_ds,
    output     [ 3:0] s1_st,
    input      [15:0] s1_din,
    input             s1_wait,
    // sub2, Microprocessor A (sheet 5A)
    output     [14:1] rom2_addr,
    output            rom2_cs,
    input             rom2_ok,
    input      [15:0] rom2_data,
    output     [15:0] s2_addr,
    output     [15:0] s2_dout,
    output            s2_rd,
    output            s2_wr,
    output            s2_bw,
    output            s2_as,
    output            s2_ds,
    output     [ 3:0] s2_st,
    input      [15:0] s2_din,
    input             s2_wait,
    // debug
    input      [ 7:0] debug_bus,
    output reg [ 7:0] st_dout
);

wire [15:0] din1, din2;
wire [ 1:0] step;
wire [ 7:0] ic25_q;
wire        tstart, tend, ovf1, ovf2, ns1, ns2, ok1, ok2, stl1, stl2, halt1, halt2,
            ic25_sel, stick_sel, nvien1_we, nvien2_we, vb_edge, cen;
reg  [ 7:0] ic25_s, ic25_u;
reg  [15:0] ic25_res;
reg  [17:0] nvh_cnt1, nvh_cnt2;
reg  [ 7:0] nvh_max1, nvh_max2, miss1, miss2;
reg         rst1, rst2, run, nvien1, nvien2, nvi1, nvi2, lvbl_l, s1_ds_l, ic25_mul,
            nvh_in1, nvh_in2, nvien1_l, nvien2_l, seen1, seen2;

assign vb_edge = lvbl_l & ~lvbl;
assign cen     = pxl2_cen & run;

// The CPUs leave reset at the start of a T-state, so their bus cycles keep
// the phase of the board's CCK against 2H. Pause stops whole T-states.
jtpole_tstate u_tstate(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .hdump      ( hdump     ),
    .step       ( step      ),
    .tstart     ( tstart    ),
    .tend       ( tend      )
);

// jtz8000 starts its first bus cycle three steps after the first enable
// that follows the reset release (verified by the bus phase monitor)
always @(posedge clk) begin
    if( rst ) begin
        rst1 <= 1;
        rst2 <= 1;
    end else if( tstart ) begin
        rst1 <= ~resb;
        rst2 <= ~resa;
    end
    if( rst )
        run <= 0;
    else if( tend )
        run <= dip_pause;
end

// ROM and IC25 decode
assign ic25_sel  = ic25 && s1_rd && s1_addr[15:13]==3'b010;
// 7FFE is past the ROM data in all sets (cfg/mame2mra.toml patches)
assign stick_sel = s1_rd && s1_addr[15:1]==15'h3fff;
assign rom1_addr = s1_addr[14:1];
assign rom2_addr = s2_addr[14:1];
assign rom1_cs   = s1_rd && !s1_addr[15] && !ic25_sel && !stick_sel;
assign rom2_cs   = s2_rd && !s2_addr[15];
assign ok1       = ~rom1_cs | rom1_ok;
assign ok2       = ~rom2_cs | rom2_ok;
assign din1      = rom1_cs ? rom1_data : ic25_sel ? {2{ic25_q}} : stick_sel ? stick : s1_din;
assign din2      = rom2_cs ? rom2_data : s2_din;

// PP2 IC25 multiplier (pp.cpp:259-283, doc/cpu.md)
assign ic25_q = s1_addr[9] ? ic25_res[15:8] : ic25_res[7:0];

always @(posedge clk) begin
    if( rst ) begin
        ic25_s   <= 0;
        ic25_u   <= 0;
        ic25_res <= 0;
        ic25_mul <= 0;
        s1_ds_l  <= 0;
    end else begin
        s1_ds_l  <= s1_ds;
        ic25_mul <= 0;
        if( s1_ds_l && !s1_ds && ic25_sel ) begin
            if( !s1_addr[9] )
                ic25_s <= s1_addr[8:1];
            else begin
                ic25_u   <= s1_addr[8:1];
                ic25_mul <= 1;
            end
        end
        if( ic25_mul ) ic25_res <= $signed({{8{ic25_s[7]}},ic25_s}) * $signed({8'd0,ic25_u});
    end
end

// NVI flip-flops (sheets 5A/5B, doc/cpu.md)
assign nvien1_we = s1_wr && s1_ds && s1_addr[15:13]==3'b011;
assign nvien2_we = s2_wr && s2_ds && s2_addr[15:13]==3'b011;

always @(posedge clk) begin
    if( rst ) begin
        nvien1 <= 0;
        nvien2 <= 0;
        nvi1   <= 0;
        nvi2   <= 0;
        lvbl_l <= 0;
    end else begin
        lvbl_l <= lvbl;
        if( nvien1_we ) nvien1 <= s1_dout[0];
        if( nvien2_we ) nvien2 <= s2_dout[0];
        nvi1 <= nvien1 && (nvi1 || vb_edge);
        nvi2 <= nvien2 && (nvi2 || vb_edge);
    end
end

// NVI budget monitor, units of 256 CPU clocks (doc/cpu.md)
always @(posedge clk) begin
    if( rst ) begin
        { nvh_in1, nvh_in2, nvien1_l, nvien2_l } <= 0;
        { nvh_max1, nvh_max2 } <= 0;
        nvh_cnt1 <= 0;
        nvh_cnt2 <= 0;
    end else begin
        nvien1_l <= nvien1;
        nvien2_l <= nvien2;
        if( vb_edge ) begin
            if( nvien1 ) begin nvh_in1 <= 1; nvh_cnt1 <= 0; end
            if( nvien2 ) begin nvh_in2 <= 1; nvh_cnt2 <= 0; end
        end else begin
            if( nvh_in1 && pxl2_cen && nvh_cnt1!=18'h3ffff ) nvh_cnt1 <= nvh_cnt1 + 1'd1;
            if( nvh_in2 && pxl2_cen && nvh_cnt2!=18'h3ffff ) nvh_cnt2 <= nvh_cnt2 + 1'd1;
            if( nvh_in1 && nvien1 && !nvien1_l ) begin
                nvh_in1 <= 0;
                if( nvh_cnt1[17:10] > nvh_max1 ) nvh_max1 <= nvh_cnt1[17:10];
            end
            if( nvh_in2 && nvien2 && !nvien2_l ) begin
                nvh_in2 <= 0;
                if( nvh_cnt2[17:10] > nvh_max2 ) nvh_max2 <= nvh_cnt2[17:10];
            end
        end
    end
end

// Lost NVI counters for debug_view (doc/cpu.md)
always @(posedge clk) begin
    if( rst ) begin
        miss1 <= 0; miss2 <= 0;
        seen1 <= 0; seen2 <= 0;
    end else begin
        if( nvi1 ) seen1 <= 1;
        if( nvi2 ) seen2 <= 1;
        if( rst1 ) seen1 <= 0;
        if( rst2 ) seen2 <= 0;
        if( vb_edge && seen1 && !rst1 && (nvi1 || !nvien1) && miss1!=8'hff ) miss1 <= miss1+8'd1;
        if( vb_edge && seen2 && !rst2 && (nvi2 || !nvien2) && miss2!=8'hff ) miss2 <= miss2+8'd1;
    end
end

always @(posedge clk) begin
    case( debug_bus[2:0] )
        0: st_dout <= { halt2, halt1, ovf2, ovf1, nvi2, nvi1, nvien2, nvien1 };
        1: st_dout <= { stl2, stl1, 1'b0, rst2, rst1, pp2, ic25, run };
        2: st_dout <= s1_addr[15:8];
        3: st_dout <= s2_addr[15:8];
        4: st_dout <= nvh_max1;
        5: st_dout <= nvh_max2;
        6: st_dout <= miss1;
        7: st_dout <= miss2;
    endcase
end

jtz8000_dual u_dual(
    .clk        ( clk       ),
    // sub1
    .rst0       ( rst1      ),
    .cen0       ( cen       ),
    .bwait0     ( s1_wait   ),
    .nvi0       ( nvi1      ),
    .ok0        ( ok1       ),
    .din0       ( din1      ),
    .addr0      ( s1_addr   ),
    .dout0      ( s1_dout   ),
    .rd0        ( s1_rd     ),
    .wr0        ( s1_wr     ),
    .bw0        ( s1_bw     ),
    .as0        ( s1_as     ),
    .ds0        ( s1_ds     ),
    .st0        ( s1_st     ),
    .ns0        ( ns1       ),
    .ovf0       ( ovf1      ),
    .stl0       ( stl1      ),
    .halt0      ( halt1     ),
    // sub2
    .rst1       ( rst2      ),
    .cen1       ( cen       ),
    .bwait1     ( s2_wait   ),
    .nvi1       ( nvi2      ),
    .ok1        ( ok2       ),
    .din1       ( din2      ),
    .addr1      ( s2_addr   ),
    .dout1      ( s2_dout   ),
    .rd1        ( s2_rd     ),
    .wr1        ( s2_wr     ),
    .bw1        ( s2_bw     ),
    .as1        ( s2_as     ),
    .ds1        ( s2_ds     ),
    .st1        ( s2_st     ),
    .ns1        ( ns2       ),
    .ovf1       ( ovf2      ),
    .stl1       ( stl2      ),
    .halt1      ( halt2     )
);

/* verilator lint_off UNUSEDSIGNAL */
wire unused = &{ns1, ns2, step};
/* verilator lint_on UNUSEDSIGNAL */

`ifdef SIMULATION
// Simulation monitors and POLE_TRACE/POLE_NVILOG logs (doc/cpu.md)
integer frame=0, stall1=0, stall2=0, lost1=0, lost2=0,
        hlen1=0, hlen2=0, hmax1=0, hmax2=0, nint1=0, nint2=0, fhnd;
reg     inh1=0, inh2=0, iret1=0, iret2=0, ovf1_l=0, ovf2_l=0, halt1_l=0, halt2_l=0;
wire    sni1 = u_dual.u_core0.sim_ni, sint1 = u_dual.u_core0.sim_int,
        sni2 = u_dual.u_core1.sim_ni, sint2 = u_dual.u_core1.sim_int;
wire [15:0] spc1 = u_dual.u_core0.sim_pc, sir1 = u_dual.u_core0.sim_ir,
            spc2 = u_dual.u_core1.sim_pc, sir2 = u_dual.u_core1.sim_ir;
wire    sstl1 = u_dual.u_cenwrap0.stall & u_dual.u_cenwrap0.nom,
        sstl2 = u_dual.u_cenwrap1.stall & u_dual.u_cenwrap1.nom;
reg     stl1_l=0, stl2_l=0;

`ifdef POLE_TRACE
    `define POLE_NVILOG
`endif
`ifdef POLE_NVILOG
initial fhnd = $fopen("nvi.log","w");
`else
initial fhnd = 0;
`endif

always @(posedge clk) begin
    if( vb_edge ) begin
        frame <= frame + 1;
        if( !rst1 && !nvien1 ) lost1 <= lost1 + 1;
        if( !rst2 && !nvien2 ) lost2 <= lost2 + 1;
    end
    if( sstl1 ) stall1 <= stall1 + 1;
    if( sstl2 ) stall2 <= stall2 + 1;
    stl1_l <= stl1;
    stl2_l <= stl2;
    if( stl1 && !stl1_l ) $display("STALL: sub1 latency wrapper stalled (frame %0d)", frame);
    if( stl2 && !stl2_l ) $display("STALL: sub2 latency wrapper stalled (frame %0d)", frame);
    halt1_l <= halt1;
    halt2_l <= halt2;
    if( halt1 && !halt1_l ) $display("ERROR: sub1 halted, unimplemented instruction (frame %0d)", frame);
    if( halt2 && !halt2_l ) $display("ERROR: sub2 halted, unimplemented instruction (frame %0d)", frame);
    ovf1_l <= ovf1;
    ovf2_l <= ovf2;
    if( ovf1 && !ovf1_l ) $display("ERROR: sub1 latency wrapper overflow (frame %0d)", frame);
    if( ovf2 && !ovf2_l ) $display("ERROR: sub2 latency wrapper overflow (frame %0d)", frame);
    // handler length, counted in pxl2_cen steps
    if( inh1 && cen ) hlen1 <= hlen1 + 1;
    if( inh2 && cen ) hlen2 <= hlen2 + 1;
    if( sint1 ) begin inh1 <= 1; hlen1 <= 0; nint1 <= nint1 + 1; end
    if( sint2 ) begin inh2 <= 1; hlen2 <= 0; nint2 <= nint2 + 1; end
    if( sni1 ) begin
        iret1 <= sir1==16'h7B00;
        if( inh1 && iret1 ) begin
            inh1 <= 0;
            if( hlen1/4 > hmax1 ) hmax1 <= hlen1/4;
            if( fhnd!=0 ) begin $fdisplay(fhnd,"sub1 frame %0d handler %0d clocks", frame, hlen1/4); $fflush(fhnd); end
        end
    end
    if( sni2 ) begin
        iret2 <= sir2==16'h7B00;
        if( inh2 && iret2 ) begin
            inh2 <= 0;
            if( hlen2/4 > hmax2 ) hmax2 <= hlen2/4;
            if( fhnd!=0 ) begin $fdisplay(fhnd,"sub2 frame %0d handler %0d clocks", frame, hlen2/4); $fflush(fhnd); end
        end
    end
    if( rst1 ) begin inh1 <= 0; iret1 <= 0; end
    if( rst2 ) begin inh2 <= 0; iret2 <= 0; end
end

`ifdef POLE_TRACE
integer ft1, ft2;
initial begin
    ft1 = $fopen("sub1.trace","w");
    ft2 = $fopen("sub2.trace","w");
end
always @(posedge clk) begin
    // flushed at once: the harness forks, and a child would write a copy of
    // any buffered data into the file
    if( sni1 ) begin $fdisplay(ft1,"%0d %04X %04X", frame, spc1, sir1); $fflush(ft1); end
    if( sni2 ) begin $fdisplay(ft2,"%0d %04X %04X", frame, spc2, sir2); $fflush(ft2); end
    if( sint1 ) begin $fdisplay(ft1,"%0d NVI", frame); $fflush(ft1); end
    if( sint2 ) begin $fdisplay(ft2,"%0d NVI", frame); $fflush(ft2); end
end
`endif

always @(posedge clk) if( vb_edge && frame%60==59 ) sub_stats;
final sub_stats;
task sub_stats; begin
    $display("jtpole_sub: frames %0d, NVI taken sub1 %0d sub2 %0d, lost (enable off at VBLANK) sub1 %0d sub2 %0d",
        frame, nint1, nint2, lost1, lost2);
    $display("jtpole_sub: longest NVI handler sub1 %0d sub2 %0d CPU clocks; wrapper stalls sub1 %0d sub2 %0d; ovf %0d %0d; lost NVI counters (debug) %0d %0d",
        hmax1, hmax2, stall1, stall2, ovf1, ovf2, miss1, miss2);
end endtask
`endif

endmodule
