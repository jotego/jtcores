/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-1-2020 */

module jtcps1_sound(
`ifdef CPS1_SAVESTATE
    input                ss_park, ss_resume, ss_hold, ss_replay,
    output               ss_entered, ss_parked, ss_replay_done,
    input                ss_req, ss_wr,
    input         [11:0] ss_addr,
    input         [15:0] ss_din,
    output        [15:0] ss_dout,
`endif
    input                rst,
    input                clk,

    input         [ 1:0] dip_fxlevel,
    // Interface with main CPU
    input         [ 7:0] snd_latch0,
    input         [ 7:0] snd_latch1,

    // ROM
    output    reg [15:0] rom_addr,
    output    reg        rom_cs,
    input         [ 7:0] rom_data,
    input                rom_ok,

    // ADPCM ROM
    output        [17:0] adpcm_addr,
    output               adpcm_cs,
    input         [ 7:0] adpcm_data,
    input                adpcm_ok,

    // Sound output, mixed by jtframe_rcmix (cfg/audio.yaml)
    output signed [15:0] fm_l,
    output signed [15:0] fm_r,
    output reg signed [13:0] pcm,
    input         [ 7:0] debug_bus
);

`ifndef NOSOUND

wire signed [13:0] oki_pre;
reg         [ 8:0] fxgain;
reg  signed [23:0] pcm_mul;
reg         [ 7:0] din, cmd_latch, dev_latch, mem_latch;
wire        [ 7:0] ram_dout, dout, oki_dout, fm_dout;
wire        [15:0] A;
reg                fm_cs, latch0_cs, latch1_cs, ram_cs, oki_cs, oki7_cs, bank_cs,
                   oki7, bank, latch_cs, dev_cs, mem_cs, rom_ok_l;
wire               cen_fm, cen_fm2, cen_oki, nc, cpu_cen, io_cs,
                   iorq_n, m1_n, rfsh_n,
                   mreq_n, int_n, WRn, oki_wrn, rd_n, wr_n, RAM_we;

`ifdef CPS1_SAVESTATE
wire        monitor_nmi, monitor_hit;
wire [ 7:0] monitor_data, fm_selected;
wire [15:0] monitor_regs, fm_shadow;
wire        ss_ram, ss_fm, ss_regs;
wire        replay_active, replay_reset, replay_wr, replay_a0;
wire [ 7:0] replay_din;

assign ss_ram  = ss_req && !ss_addr[11];
assign ss_fm   = ss_req && ss_addr[11:9]==3'b100;
assign ss_regs = ss_req && ss_addr[11:9]==3'b101;
assign ss_dout = ss_ram ? {8'd0,ram_dout} : ss_fm && ss_addr[8:0]<=9'd264 ? fm_shadow :
                 ss_regs && ss_addr[2:0]<2 ? monitor_regs :
                 ss_regs && ss_addr[2:0]==2 ? {fm_selected,6'd0,bank,oki7} : 16'd0;

jtcps1_ss_z80 u_monitor(
    .clk(clk), .cen(cpu_cen), .reset_n(~rst),
    .park_req(ss_park), .entered(ss_entered), .parked(ss_parked), .resume(ss_resume),
    .a(A), .m1_n(m1_n), .mreq_n(mreq_n), .iorq_n(iorq_n), .rd_n(rd_n), .wr_n(wr_n),
    .wait_n(1'b1), .dout(dout), .din_bus(din),
    .nmi_park(monitor_nmi), .sel_mon(monitor_hit), .mon_data(monitor_data),
    .ss_sel(ss_addr[0]), .ss_wr(ss_regs && ss_wr && ss_addr[2:0]<2),
    .ss_wdata(ss_din), .ss_rdata(monitor_regs)
);

jtcps1_ss_fm u_fm_state(
    .clk(clk), .rst(rst), .cen(cen_fm),
    .chip_wr(fm_cs && !WRn), .chip_a0(A[0]), .chip_busy(fm_dout[7]), .chip_din(dout),
    .ss_req(ss_fm && ss_addr[8:0]<=9'd264), .ss_wr(ss_wr),
    .ss_addr(ss_addr[8:0]), .ss_din(ss_din), .ss_dout(fm_shadow),
    .ss_sel_wr(ss_regs && ss_wr && ss_addr[2:0]==2), .selected(fm_selected),
    .replay(ss_replay), .replay_done(ss_replay_done), .replay_active(replay_active), .replay_reset(replay_reset),
    .replay_wr(replay_wr), .replay_a0(replay_a0), .replay_din(replay_din)
);
`endif

assign RAM_we   = ram_cs && !WRn;
assign WRn      = wr_n | mreq_n;
assign adpcm_cs = 1'b1;
assign oki_wrn  = ~(oki_cs & ~WRn);
assign io_cs    = !mreq_n && rfsh_n && A[15:12] == 4'b1111;

// OSD FX level: the PCM channel is scaled by 1/3, 1/3, 2/3 and 1 (x256)
// Levels 0 and 1 are equal, as in the former mixer. cfg/audio.yaml sets the
// PCM/FM balance for level 2
always @(posedge clk) begin
    case(dip_fxlevel)
        0,1: fxgain <= 9'd85;
        2:   fxgain <= 9'd171;
        3:   fxgain <= 9'd256;
    endcase
    pcm_mul <= oki_pre * $signed({1'b0,fxgain});
    pcm     <= pcm_mul[21:8];
end

jtframe_cen3p57 u_fmcen(
    .rst        (  rst       ),
    .clk        (  clk       ),       // 48 MHz
    .cen_3p57   (  cen_fm    ),
    .cen_1p78   (  cen_fm2   )
);

jtframe_frac_cen u_okicen(
    .rst        (  rst              ),
    .clk        (  clk              ),
    .n          ( 10'd1             ),
    .m          ( 10'd48            ),
    .cen        ( { nc, cen_oki }   ),
    .cenb       (                   )
);

always @(posedge clk) begin
    if ( rst ) begin
        rom_cs    <= 1'b0;
        rom_addr  <= 16'd0;
        ram_cs    <= 1'b0;
        fm_cs     <= 1'b0;
        oki_cs    <= 1'b0;
        bank_cs   <= 1'b0;
        oki7_cs   <= 1'b0;
        latch0_cs <= 1'b0;
        latch1_cs <= 1'b0;
    end else begin
        rom_cs    <= rfsh_n && !mreq_n && !rd_n && (!A[15] || A[15:14]==2'b10)
`ifdef CPS1_SAVESTATE
                     && !monitor_hit
`endif
                     ;
        rom_addr  <= A[15] ? { 1'b1, bank, A[13:0] } : { 1'b0, A[14:0] };
        ram_cs    <= rfsh_n && !mreq_n && A[15:12] == 4'b1101;
        fm_cs     <= io_cs && A[3:1]==3'd0;
        oki_cs    <= io_cs && A[3:1]==3'd1;
        bank_cs   <= io_cs && A[3:1]==3'd2;
        oki7_cs   <= io_cs && A[3:1]==3'd3;
        latch0_cs <= io_cs && A[3:1]==3'd4;
        latch1_cs <= io_cs && A[3:1]==3'd5;
    end
end

always @(posedge clk, posedge rst) begin
    if(rst) begin
        bank <= 1'b0;
        oki7 <= 1'b0;
`ifdef CPS1_SAVESTATE
    end else if(ss_regs && ss_wr && ss_addr[2:0]==2) begin
        {bank,oki7} <= ss_din[1:0];
`endif
    end else if(!wr_n && cen_fm) begin
        if(bank_cs) bank <= dout[0];
        if(oki7_cs) oki7 <= dout[0];
    end
end

jtframe_ram #(.AW(11)) u_ram(
    .clk    ( clk      ),
    .cen    ( 1'b1     ),
`ifdef CPS1_SAVESTATE
    .data   ( ss_ram ? ss_din[7:0] : dout ),
    .addr   ( ss_ram ? ss_addr[10:0] : A[10:0] ),
    .we     ( ss_ram ? ss_wr : RAM_we ),
`else
    .data   ( dout     ),
    .addr   ( A[10:0]  ),
    .we     ( RAM_we   ),
`endif
    .q      ( ram_dout )
);

// As we operate much faster than cen_fm, the input data mux is done
// in two clock cycles. Data will always be ready before next cen_fm pulse
//
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        din     <= 8'hff;
        rom_ok_l <= 1'b0;
    end
    else begin
        cmd_latch <= latch0_cs ? snd_latch0 : snd_latch1;
        latch_cs  <= latch1_cs | latch0_cs;
        dev_latch <= fm_cs ? fm_dout : oki_dout;
        dev_cs    <= fm_cs | oki_cs;
        mem_latch <= ram_cs ? ram_dout : rom_data;
        mem_cs    <= ram_cs | rom_cs;
        // The Z80 wait logic releases its lock one clock after this
        // sample, when the corresponding byte has reached din.
        rom_ok_l  <= rom_cs && rom_ok;
        case( 1'b1 )
            dev_cs:    din <= dev_latch;
            latch_cs:  din <= cmd_latch;
            mem_cs:    din <= mem_latch;
            default:   din <= 8'hff;
        endcase
    end
end

jtframe_z80_romwait u_cpu(
    .rst_n      ( ~rst        ),
    .clk        ( clk         ),
    .cen        ( cen_fm      ),
    .cpu_cen    ( cpu_cen     ),
`ifdef CPS1_SAVESTATE
    .int_n      ( int_n | ss_entered ),
    .nmi_n      ( ~monitor_nmi ),
`else
    .int_n      ( int_n       ),
    .nmi_n      ( 1'b1        ),
`endif
    .busrq_n    ( 1'b1        ),
    .m1_n       ( m1_n        ),
    .mreq_n     ( mreq_n      ),
    .iorq_n     ( iorq_n      ),
    .rd_n       ( rd_n        ),
    .wr_n       ( wr_n        ),
    .rfsh_n     ( rfsh_n      ),
    .halt_n     (             ),
    .busak_n    (             ),
    .A          ( A           ),
`ifdef CPS1_SAVESTATE
    .din        ( monitor_hit ? monitor_data : din ),
`else
    .din        ( din         ),
`endif
    .dout       ( dout        ),
    // manage access to ROM data from SDRAM
    .rom_cs     ( rom_cs      ),
    .rom_ok     ( rom_ok_l   )
);
/* verilator tracing_off */
jt51 u_jt51(
`ifdef CPS1_SAVESTATE
    .rst        ( rst | replay_reset ),
    .clk        ( clk       ),
    .cen        ( cen_fm && (!ss_hold || replay_active) ),
    .cen_p1     ( cen_fm2 && (!ss_hold || replay_active) ),
    .cs_n       ( replay_active ? 1'b0 : !fm_cs ),
    .wr_n       ( replay_active ? !replay_wr : WRn ),
    .a0         ( replay_active ? replay_a0 : A[0] ),
    .din        ( replay_active ? replay_din : dout ),
`else
    .rst        ( rst       ), // reset
    .clk        ( clk       ), // main clock
    .cen        ( cen_fm    ),
    .cen_p1     ( cen_fm2   ),
    .cs_n       ( !fm_cs    ), // chip select
    .wr_n       ( WRn       ), // write
    .a0         ( A[0]      ),
    .din        ( dout      ), // data in
`endif
    .dout       ( fm_dout   ), // data out
    .ct1        (           ),
    .ct2        (           ),
    .irq_n      ( int_n     ),  // I do not synchronize this signal
    // Low resolution output (same as real chip)
    .sample     (           ),
    .left       (           ),
    .right      (           ),
    // Full resolution output
    .xleft      ( fm_l      ),
    .xright     ( fm_r      )
);
/* verilator tracing_on */
jt6295 #(.INTERPOL(0)) u_adpcm(
`ifdef CPS1_SAVESTATE
    .rst        ( rst | replay_reset ),
    .clk        ( clk       ),
    .cen        ( cen_oki && !ss_hold ),
`else
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen_oki   ),
`endif
    .ss         ( oki7      ),
    // CPU interface
    .wrn        ( oki_wrn   ),  // active low
    .din        ( dout      ),
    .dout       ( oki_dout  ),
    // ROM interface
    .rom_addr   ( adpcm_addr),
    .rom_data   ( adpcm_data),
    .rom_ok     ( adpcm_ok  ),
    // Sound output
    .sound      ( oki_pre   ),
    .sample     (           )
);

`else

`ifdef CPS1_SAVESTATE
assign ss_entered = 0;
assign ss_parked = 1;
assign ss_replay_done = ss_replay;
assign ss_dout = 0;
`endif

assign adpcm_addr = 18'd0;
assign adpcm_cs   = 1'b0;
assign fm_l       = 16'sd0;
assign fm_r       = 16'sd0;

initial begin
    rom_addr = 16'd0;
    rom_cs   = 1'b0;
    pcm      = 14'sd0;
end

`endif

endmodule
