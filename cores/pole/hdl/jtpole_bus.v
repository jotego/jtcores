/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Shared system bus: bus slots, WAIT, video RAM CPU port, VHP/RVP/CHACL. See doc/bus.md

module jtpole_bus(
    input             rst,
    input             clk,
    input             pxl2_cen,     // 12.288 MHz
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,        // hdump[1] is 2H: bus slot phase
    // sub1
    input      [15:0] s1_addr,
    input      [15:0] s1_dout,
    input             s1_rd,
    input             s1_wr,
    input             s1_bw,
    input             s1_as,
    input             s1_ds,
    input      [ 3:0] s1_st,
    output reg [15:0] s1_din,
    output            s1_wait,
    // sub2
    input      [15:0] s2_addr,
    input      [15:0] s2_dout,
    input             s2_rd,
    input             s2_wr,
    input             s2_bw,
    input             s2_as,
    input             s2_ds,
    input      [ 3:0] s2_st,
    output reg [15:0] s2_din,
    output            s2_wait,
    // Z80
    input      [15:0] z_addr,
    input      [ 7:0] z_dout,
    input             z_cs,         // 4000-5FFF, MREQ and RD or WR active
    input             z_rnw,
    output reg [ 7:0] z_din,
    output            z_wait_n,
    input             chacl_we,
    // video RAMs, CPU port
    output     [11:1] oram_addr,
    output     [15:0] oram_din,
    output     [ 1:0] oram_we,
    input      [15:0] oram_dout,
    output     [11:1] rvram_addr,
    output     [15:0] rvram_din,
    output     [ 1:0] rvram_we,
    input      [15:0] rvram_dout,
    output     [11:1] vvram_addr,
    output     [15:0] vvram_din,
    output     [ 1:0] vvram_we,
    input      [15:0] vvram_dout,
    // video RAM decoder PROMs 6E/6D
    output     [ 4:0] vdec_addr,
    input      [ 7:0] vdec0_data,
    input      [ 7:0] vdec1_data,
    // video registers
    output     [ 9:0] vhp,
    output     [11:0] rvp,
    output            chacl,
    // ioctl dump of the registers (after the BRAM data)
    input      [ 2:0] ioctl_addr,
    output     [ 7:0] ioctl_din,
    // debug
    input      [ 7:0] debug_bus,
    output     [ 7:0] st_dout
);

// The CPU half of 2H: sheets 8A (LS109 6L cleared by /2H), 11A and the 6D/6E
// PROM rows of sheet 12A give the bus to the video while 2H=1 (doc/bus.md)
parameter CPU_2H = 1'b0;

wire [15:0] mmr_dout;
wire [ 8:0] h1, h3;
wire [ 1:0] step;
wire        tstart, tend, slot1, slot2, z_req, sh1, sh2, rise1, rise2,
            cand1, cand2, rgn_o, rgn_rv, rgn_vv, we_now, rd_now;
reg  [15:0] a_din, mmr_din, rd_mux, l1_din, l2_din, oram_q;
reg  [13:0] a_addr, l1_addr, l2_addr;   // a_addr[13:11]: region, [10:0]: word
reg  [12:0] lz_addr;
reg  [ 7:0] lz_din;
reg         lz_wr, rd_lz;
reg  [ 1:0] a_lane, mmr_dsn, l1_lane, l2_lane, mmr_addr;
reg         as1_l, as2_l, gnt1, gnt2, nxt1, nxt2, acc1, acc2, accz, z_done,
            l1_wr, l2_wr, l1_mmr, l2_mmr, l1_a8, l2_a8, rd_l1, rd_l2,
            a_wr, a_mmr, mmr_cs, chacl_pend, chacl_d, tend_l;

assign h1        = hdump + 9'd1;
assign h3        = hdump + 9'd3;
// At tend of T-state t, hdump is the second (odd) pixel of t: T-state t+1
// covers hdump+1/+2 and t+2 covers hdump+3/+4
assign slot1     = h1[1]==CPU_2H;
assign slot2     = h3[1]==CPU_2H;
assign sh1       = s1_addr[15] & (s1_rd | s1_wr);
assign sh2       = s2_addr[15] & (s2_rd | s2_wr);
assign rise1     = s1_as & ~as1_l;
assign rise2     = s2_as & ~as2_l;
assign cand1     = sh1 & ~gnt1 & ~rise1;
assign cand2     = sh2 & ~gnt2 & ~rise2;
assign s1_wait   = sh1 & ~gnt1;
assign s2_wait   = sh2 & ~gnt2;
assign z_req     = z_cs & ~z_done & ~accz;
assign z_wait_n  = ~(z_cs & ~z_done);
assign vdec_addr = 0;
assign rgn_o     = a_addr[13:11]==3'b000;
assign rgn_rv    = a_addr[13:11]==3'b001;
assign rgn_vv    = a_addr[13:11]==3'b010;
assign we_now    = pxl2_cen && step==1 && a_wr && (acc1 | acc2 | accz); // second step of the slot
assign rd_now    = nxt1 | nxt2;
assign oram_addr  = a_addr[10:0];
assign rvram_addr = a_addr[10:0];
assign vvram_addr = a_addr[10:0];
assign oram_din   = a_din;
assign rvram_din  = a_din;
assign vvram_din  = a_din;
assign oram_we    = {2{we_now & rgn_o }} & a_lane;
assign rvram_we   = {2{we_now & rgn_rv}} & a_lane;
assign vvram_we   = {2{we_now & rgn_vv}} & a_lane;

jtpole_tstate u_tstate(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl2_cen   ( pxl2_cen  ),
    .hdump      ( hdump     ),
    .step       ( step      ),
    .tstart     ( tstart    ),
    .tend       ( tend      )
);

// Grants: Z8002 slot at t+2, Z80 at t+1 (doc/bus.md)
always @(posedge clk) begin
    if( rst ) begin
        as1_l  <= 0; as2_l <= 0;
        gnt1   <= 0; gnt2  <= 0;
        nxt1   <= 0; nxt2  <= 0;
        acc1   <= 0; acc2  <= 0; accz <= 0;
        z_done <= 0;
        l1_addr <= 0; l1_din <= 0; l1_wr <= 0; l1_lane <= 0; l1_mmr <= 0; l1_a8 <= 0;
        l2_addr <= 0; l2_din <= 0; l2_wr <= 0; l2_lane <= 0; l2_mmr <= 0; l2_a8 <= 0;
        lz_addr <= 0; lz_din <= 0; lz_wr <= 0;
    end else begin
        as1_l <= s1_as;
        as2_l <= s2_as;
        if( rise1 ) gnt1 <= 0;
        if( rise2 ) gnt2 <= 0;
        // a new Z80 access: MREQ/RD/WR released, or another address or direction
        if( !z_cs || (z_done && (z_addr[12:0]!=lz_addr || z_rnw==lz_wr)) ) z_done <= 0;
        if( rd_lz ) z_done <= 1;
        if( tend ) begin
            acc1 <= nxt1;
            acc2 <= nxt2;
            nxt1 <= 0;
            nxt2 <= 0;
            accz <= slot1 & z_req & ~nxt1 & ~nxt2;
            if( slot1 && z_req && !nxt1 && !nxt2 ) begin
                lz_addr <= z_addr[12:0];
                lz_din  <= z_dout;
                lz_wr   <= ~z_rnw;
            end
            if( slot2 && cand2 ) begin
                gnt2    <= 1;
                nxt2    <= 1;
                l2_addr <= s2_addr[14:1];
                l2_din  <= s2_dout;
                l2_wr   <= s2_wr;
                l2_lane <= s2_bw ? (s2_addr[0] ? 2'b01 : 2'b10) : 2'b11;
                l2_mmr  <= s2_addr[14] && s2_addr[10:9]==2'b00;
                l2_a8   <= s2_addr[8];
            end else if( slot2 && cand1 ) begin
                gnt1    <= 1;
                nxt1    <= 1;
                l1_addr <= s1_addr[14:1];
                l1_din  <= s1_dout;
                l1_wr   <= s1_wr;
                l1_lane <= s1_bw ? (s1_addr[0] ? 2'b01 : 2'b10) : 2'b11;
                l1_mmr  <= s1_addr[14] && s1_addr[10:9]==2'b00;
                l1_a8   <= s1_addr[8];
            end
        end
    end
end

// RAM port: the slot owner writes; the next owner reads in the T-state
// before its slot (a video half, so no other access can come in between)
always @* begin
    a_addr = 0;
    a_din  = 0;
    a_lane = 0;
    a_wr   = 0;
    a_mmr  = 0;
    if( acc2 || acc1 ) begin
        a_addr = acc2 ? l2_addr : l1_addr;
        a_din  = acc2 ? l2_din  : l1_din;
        a_wr   = acc2 ? l2_wr   : l1_wr;
        a_lane = acc2 ? l2_lane : l1_lane;
        a_mmr  = acc2 ? l2_mmr  : l1_mmr;
    end else if( accz ) begin
        a_addr = { 1'b0, lz_addr };
        a_din  = { lz_din, lz_din };
        a_wr   = lz_wr;
        a_lane = 2'b01;
    end else if( rd_now ) begin
        a_addr = nxt2 ? l2_addr : l1_addr;
    end
end

`ifdef SIMULATION `ifdef POLE_RAILS
// POLE_RAILS: MAME speed and invincibility cheats, simulation only (doc/bus.md)
reg  [10:0] rails_a;
reg  [31:0] rails_t=0;
wire        rails_on = rails_t >= `POLE_RAILS*50688;
always @(posedge clk) begin
    rails_a <= oram_addr;
    if( tend && rails_t!=32'hffff_ffff ) rails_t <= rails_t+1;
end
always @* begin
    oram_q = oram_dout;
    if( rails_on && rails_a==11'h0b8 ) oram_q[7:0] = 8'hff;
    if( rails_on && rails_a==11'h630 ) oram_q[7:0] = 8'h01;
end
`define POLE_RAILS_SIM
`endif `endif
`ifndef POLE_RAILS_SIM
always @* oram_q = oram_dout;
`endif
`undef POLE_RAILS_SIM

always @* begin
    rd_mux = 16'h0000;    // unmapped reads: 0, as MAME
    if( rgn_o  ) rd_mux = oram_q;
    if( rgn_rv ) rd_mux = rvram_dout;
    if( rgn_vv ) rd_mux = vvram_dout;
end

// Read data two clocks after the grant, held until the next access
always @(posedge clk) begin
    if( rst ) begin
        rd_l1  <= 0;
        rd_l2  <= 0;
        rd_lz  <= 0;
        tend_l <= 0;
        s1_din <= 0;
        s2_din <= 0;
        z_din  <= 0;
    end else begin
        tend_l <= tend;
        rd_l1  <= rd_now & nxt1;
        rd_l2  <= rd_now & nxt2;
        rd_lz  <= accz & tend_l;
        if( rd_l1 ) s1_din <= rd_mux;
        if( rd_l2 ) s2_din <= rd_mux;
        if( rd_lz ) z_din  <= rd_mux[7:0];
    end
end

// VHP, RVP (Z8002 writes) and CHACL (Z80 LS259 bit 7)
always @(posedge clk) begin
    if( rst ) begin
        mmr_cs     <= 0;
        mmr_addr   <= 0;
        mmr_dsn    <= 2'b11;
        mmr_din    <= 0;
        chacl_pend <= 0;
        chacl_d    <= 0;
    end else begin
        mmr_cs <= 0;
        if( chacl_we ) begin
            chacl_pend <= 1;
            chacl_d    <= z_dout[0];
        end
        if( we_now && a_mmr && !accz ) begin
            mmr_cs   <= 1;
            mmr_addr <= { 1'b0, acc2 ? l2_a8 : l1_a8 };
            mmr_dsn  <= ~a_lane;
            mmr_din  <= a_din;
        end else if( chacl_pend ) begin
            chacl_pend <= chacl_we;
            mmr_cs     <= 1;
            mmr_addr   <= 2'd2;
            mmr_dsn    <= 2'b10;
            mmr_din    <= { 15'd0, chacl_d };
        end
    end
end

jtpole_vmmr_mmr u_vmmr(
    .rst        ( rst        ),
    .clk        ( clk        ),

    .cs         ( mmr_cs     ),
    .addr       ( mmr_addr   ),
    .rnw        ( 1'b0       ),
    .din        ( mmr_din    ),
    .dout       ( mmr_dout   ),
    .dsn        ( mmr_dsn    ),

    .vhp        ( vhp        ),
    .rvp        ( rvp        ),
    .chacl      ( chacl      ),

    .ioctl_addr ( ioctl_addr ),
    .ioctl_din  ( ioctl_din  ),

    .debug_bus  ( debug_bus  ),
    .st_dout    ( st_dout    )
);

/* verilator lint_off UNUSEDSIGNAL */
wire unused = &{ pxl_cen, s1_ds, s2_ds, s1_st, s2_st, vdec0_data, vdec1_data,
                 mmr_dout, step, z_addr[15:13], h1[8:2], h1[0], h3[8:2], h3[0] };
/* verilator lint_on UNUSEDSIGNAL */

`ifdef SIMULATION
// Checks (print ERROR) and wait-state statistics (doc/bus.md)
integer w, nz=0, n1=0, n2=0, sw1=0, sw2=0, swz=0, tcnt=0, k, t1as=0, t2as=0, tzrq=0;
integer h1w[0:7], h2w[0:7], hzw[0:7];
reg [1:0] last_step;
reg       zrq_l;
initial begin
    last_step = 0;
    zrq_l     = 0;
    for(k=0;k<8;k=k+1) begin h1w[k]=0; h2w[k]=0; hzw[k]=0; end
end
always @(posedge clk) begin
    if( pxl2_cen ) last_step <= step;
    if( tend ) tcnt = tcnt + 1;
    if( rise1 ) begin
        t1as = tcnt;
        if( last_step!=0 ) $display("ERROR: sub1 bus cycle out of phase (step %0d) at %t", last_step, $time);
    end
    if( rise2 ) begin
        t2as = tcnt;
        if( last_step!=0 ) $display("ERROR: sub2 bus cycle out of phase (step %0d) at %t", last_step, $time);
    end
    if( tend && (acc1 || acc2 || accz) && hdump[1]!=CPU_2H )
        $display("ERROR: jtpole_bus access outside the CPU half of 2H at %t", $time);
    zrq_l <= z_cs & ~z_done;
    if( z_cs && !z_done && !zrq_l ) tzrq = tcnt;
    if( tend && acc1 ) begin w=tcnt-t1as-3; n1=n1+1; sw1=sw1+w; h1w[w>7?7:w<0?0:w]=h1w[w>7?7:w<0?0:w]+1; end
    if( tend && acc2 ) begin w=tcnt-t2as-3; n2=n2+1; sw2=sw2+w; h2w[w>7?7:w<0?0:w]=h2w[w>7?7:w<0?0:w]+1; end
    if( tend && accz ) begin w=tcnt-tzrq-2; nz=nz+1; swz=swz+w; hzw[w>7?7:w]=hzw[w>7?7:w]+1; end
end
task bus_stats; begin
    $display("jtpole_bus: shared accesses sub1 %0d sub2 %0d z80 %0d; wait T-states sub1 %0d sub2 %0d z80 %0d",
        n1, n2, nz, sw1, sw2, swz);
    $display("jtpole_bus: sub1 waits/access histogram 0..7+: %0d %0d %0d %0d %0d %0d %0d %0d",
        h1w[0],h1w[1],h1w[2],h1w[3],h1w[4],h1w[5],h1w[6],h1w[7]);
    $display("jtpole_bus: sub2 waits/access histogram 0..7+: %0d %0d %0d %0d %0d %0d %0d %0d",
        h2w[0],h2w[1],h2w[2],h2w[3],h2w[4],h2w[5],h2w[6],h2w[7]);
    $display("jtpole_bus: z80 T-states from request to slot 0..7+: %0d %0d %0d %0d %0d %0d %0d %0d",
        hzw[0],hzw[1],hzw[2],hzw[3],hzw[4],hzw[5],hzw[6],hzw[7]);
end endtask
final bus_stats;

`ifdef POLE_ROADLOG
// CPU writes to the road offset table (rvram 380-3FF), with the time
integer froadw;
initial froadw=$fopen("roadw.log","w");
always @(posedge clk) if( |rvram_we && rvram_addr[10:7]==4'b0111 ) begin
    $fdisplay(froadw,"W %0t %03x %04x %0d%0d%0d", $time, rvram_addr, rvram_din, acc1, acc2, accz); $fflush(froadw);
end
`endif

`ifdef POLE_TRACE
// Copy of the CPU-written RAM (the bus is the only writer of the CPU port):
// every 60 frames of 50688 T-states to vram_cpu_<s>.hex, with the statistics
reg [15:0] vcopy[0:6143];
integer tsec=0, nsec=0;
initial for(k=0;k<6144;k=k+1) vcopy[k]=0;
always @(posedge clk) begin
    if( we_now && a_addr[13:11]<=3'b010 ) begin
        if( a_lane[1] ) vcopy[{a_addr[12:11],a_addr[10:0]}][15:8] <= a_din[15:8];
        if( a_lane[0] ) vcopy[{a_addr[12:11],a_addr[10:0]}][ 7:0] <= a_din[ 7:0];
    end
    if( tend ) begin
        tsec = tsec + 1;
        if( tsec==50688*60 ) begin
            tsec = 0;
            nsec = nsec + 1;
            $writememh($sformatf("vram_cpu_%0d.hex", nsec), vcopy);
            bus_stats;
        end
    end
end
`endif
`endif

endmodule
