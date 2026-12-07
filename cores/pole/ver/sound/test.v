/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns / 1ps

// Replays the Z80 side of a MAME polepos run (polesnd.lua + mksnd.py) into
// jtpole_sound and records its outputs. See README.md
//
// clk is the core clock (49.152 MHz) with pxl_cen every eight cycles. One
// tick of the stimulus file is one pixel (6.144 MHz). hdump/vdump are 0 at
// tick 0, as MAME's screen.
//
// The Z80 writes go to the sound RAM (83C0-83FF), to the engine latches
// (A200/A300, cleared by CLSON as LS174 12A/11A), to the LS259 (CLSON bit 2,
// IOSEL bit 1) and to a jtcus06 that drives the 52XX/54XX inputs.
//
// Outputs (in the run folder):
//   snd.raw   48 kHz, int16 little endian, 16 channels: snd_l snd_r
//             sound1-4 node1-4 engsnd chanl1-4 (1 V = 8192) and the DAC
//             inputs {snd52, snd54_2, snd54_1, snd54_0}
//   dac.txt   every change of the 52XX/54XX outputs: tick, CHANL (1-4), value
//   frames.txt  per frame: frame, ADCLK pulses, XSOUND, XSON, then per
//             voice the accumulator advance, the frequency and the accumulator
// Macros: STIM (stimulus file), END_FRAME (last frame replayed)

module test;

`ifndef STIM
    `define STIM "snd.txt"
`endif
`ifndef END_FRAME
    `define END_FRAME 1000000
`endif

localparam [24:0] OFS52 = 25'h8 + 25'h3F540, OFS54 = 25'h8 + 25'h3FD40,
                  OFSPCM= 25'h8 + 25'h18000, OFSENG = 25'h8 + 25'h14000,
                  OFSWAV= 25'h8 + 25'h3F040;

reg         clk = 0, rst = 1;
reg  [ 2:0] cen_cnt = 0;
reg  [63:0] tick = 0;
reg  [ 8:0] hdump;
wire        pxl_cen;
// Z80 side
reg         cpu_a8 = 0, n06_we = 0, iosel = 0, clson = 0;
reg  [ 7:0] cpu_dout = 0;
reg  [ 5:0] xsound = 0, xson = 0;
// sound RAM
reg  [ 7:0] sndram[0:1023];
reg  [ 7:0] scan_din;
wire [ 9:0] scan_addr;
wire [ 7:0] scan_dout;
wire        scan_we;
// customs
wire [ 7:0] n06_dout, n06_din, wr_data;
wire [ 3:0] io_n, wr;
wire [ 1:0] n06_cs, n06_wr;
wire        nmi_n, rw06, cen64;
// ROMs
wire [ 7:0] wave_addr, wave_q, eng_data, pcm_data, mcu52_data, mcu54_data;
wire [13:0] eng_addr;
wire [14:0] pcm_addr;
wire [ 9:0] mcu52_addr, mcu54_addr;
wire        eng_cs, pcm_cs, eng_ok;
// outputs
wire signed [15:0] snd_l, snd_r;
wire [ 7:0] st_dout;

integer     fdac, fd, fout, ffr, nread, frame = 0, i, v, nadclk = 0;
reg  [63:0] ev_t;
integer     ev_k, ev_a, ev_b;
reg         ev_ok;
reg  [23:0] acc_l[0:7], acc_n;
reg  [15:0] fq;

// SDRAM latency of the engine ROM bus: eng_ok comes ENG_LAT clk after an
// address change
`ifndef ENG_LAT
    `define ENG_LAT 40
`endif
reg  [13:0] eng_al;
integer     eng_wait = 0;
always @(posedge clk) begin
    eng_al <= eng_addr;
    eng_wait <= eng_al != eng_addr ? 0 : eng_wait + 1;
end
assign eng_ok  = eng_wait >= `ENG_LAT && eng_al == eng_addr;
assign pxl_cen = cen_cnt == 3'd7;
assign cen64   = pxl_cen && hdump[6:0]==7'h7f;
assign n06_cs  = ~io_n[3:2];
assign n06_wr  = wr[3:2];
assign n06_dout= wr_data;

always #10.1725 clk = ~clk;  // 49.152 MHz

always @(posedge clk) begin
    cen_cnt <= cen_cnt + 3'd1;
    if( pxl_cen ) tick <= tick + 1'd1;
end

always @* hdump = tick % 384;

// sound RAM: Z80 port written by the stimulus, scan port
always @(posedge clk) begin
    scan_din <= sndram[scan_addr];
    if( scan_we ) sndram[scan_addr] <= scan_dout;
end

// recording at 48 kHz
always @(posedge clk) begin
    if( pxl_cen && hdump[6:0]==0 && fout!=0 ) begin
        w16(snd_l); w16(snd_r);
        w16(uut.sound1); w16(uut.sound2); w16(uut.sound3); w16(uut.sound4);
        w16(uut.node1); w16(uut.node2); w16(uut.node3); w16(uut.node4);
        w16(uut.engsnd);
        w16(uut.chanl1); w16(uut.chanl2); w16(uut.chanl3); w16(uut.chanl4);
        w16({uut.snd52, uut.snd54_2, uut.snd54_1, uut.snd54_0});
    end
    if( uut.u_eng.adclk ) nadclk = nadclk + 1;
end

// 52XX/54XX output changes. CHANL1 = 54XX out2, CHANL2 = out1, CHANL3 = out0
reg [15:0] dac_l = 16'hffff;
wire [15:0] dac_now = {uut.snd52, uut.snd54_2, uut.snd54_1, uut.snd54_0};
always @(posedge clk) begin
    dac_l <= dac_now;
    if( fdac!=0 && !rst ) begin
        if( dac_now[11: 8]!=dac_l[11: 8] ) $fwrite(fdac, "%0d 1 %0d\n", tick, dac_now[11: 8]);
        if( dac_now[ 7: 4]!=dac_l[ 7: 4] ) $fwrite(fdac, "%0d 2 %0d\n", tick, dac_now[ 7: 4]);
        if( dac_now[ 3: 0]!=dac_l[ 3: 0] ) $fwrite(fdac, "%0d 3 %0d\n", tick, dac_now[ 3: 0]);
        if( dac_now[15:12]!=dac_l[15:12] ) $fwrite(fdac, "%0d 4 %0d\n", tick, dac_now[15:12]);
    end
end

task w16(input [15:0] s);
    $fwrite(fout, "%c%c", s[7:0], s[15:8]);
endtask

task read_event;
    begin
        nread = $fscanf(fd, "%d %d %d %d\n", ev_t, ev_k, ev_a, ev_b);
        ev_ok = nread == 4;
    end
endtask

// per frame: ADCLK pulses and accumulator advance of each voice
task frame_report;
    begin
        $fwrite(ffr, "%0d %0d %0d %0d", frame, nadclk, xsound, xson);
        nadclk = 0;
        for( v=0; v<8; v=v+1 ) begin
            acc_n = { sndram[10'h3e2+v*4], sndram[10'h3e1+v*4], sndram[10'h3e0+v*4] };
            fq    = { sndram[10'h3c1+v*4], sndram[10'h3c0+v*4] };
            $fwrite(ffr, " %0d %0d %0d", (acc_n - acc_l[v]) & 24'hffffff, fq, acc_n);
            acc_l[v] = acc_n;
        end
        $fwrite(ffr, "\n");
    end
endtask

initial begin
    for( i=0; i<1024; i=i+1 ) sndram[i] = 0;
    for( i=0; i<8; i=i+1 ) acc_l[i] = 0;
    fout = $fopen("snd.raw", "wb");
    ffr  = $fopen("frames.txt", "w");
    fdac = $fopen("dac.txt", "w");
    fd = $fopen(`STIM, "r");
    if( fd==0 ) begin
        $display("FAIL: cannot open %s", `STIM);
        $finish;
    end
    read_event;
    repeat(40) @(posedge clk);
    rst = 0;
    while( ev_ok && frame < `END_FRAME ) begin
        while( tick < ev_t ) begin
            @(posedge clk);
            #1;
        end
        case( ev_k )
            0: begin    // 06XX write
                cpu_a8   = ev_a[0];
                cpu_dout = ev_b[7:0];
                n06_we   = 1;
                @(posedge clk); #1;
                n06_we   = 0;
            end
            2: begin    // LS259
                case( ev_a )
                    1: iosel = ev_b[0];
                    2: begin
                        clson = ev_b[0];
                        if( !clson ) begin xsound = 0; xson = 0; end
                    end
                    default:;
                endcase
            end
            7: begin
                frame = ev_a;
                frame_report;
            end
            8: sndram[10'h3c0 | ev_a] = ev_b[7:0];
            9: if( clson ) xsound = ev_b[5:0];
            10: if( clson ) xson = ev_b[5:0];
            default:;
        endcase
        read_event;
    end
    $display("frames %0d", frame);
    $display("engine ROM bytes late at the DAC sample: %0d", uut.u_eng.late);
    $fclose(fout);
    $fclose(ffr);
    $fclose(fdac);
    $finish;
end

jtcus06 u_06(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen64     ),
    .sel        ( cpu_a8    ),
    .we         ( n06_we    ),
    .din        ( cpu_dout  ),
    .dout       ( n06_din   ),
    .nmi_n      ( nmi_n     ),
    .io_n       ( io_n      ),
    .rw         ( rw06      ),
    .wr_data    ( wr_data   ),
    .wr         ( wr        ),
    .rd0        ( 8'hff     ),
    .rd1        ( 8'hff     ),
    .rd2        ( 8'hff     ),
    .rd3        ( 8'hff     )
);

jtpole_sound uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    .dip_pause  ( 1'b1      ),
    .clson      ( clson     ),
    .iosel      ( iosel     ),
    .xsound     ( xsound    ),
    .xson       ( xson      ),
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    .scan_addr  ( scan_addr ),
    .scan_dout  ( scan_dout ),
    .scan_we    ( scan_we   ),
    .scan_din   ( scan_din  ),
    .wave_addr  ( wave_addr ),
    .wave_data  ( wave_q[3:0] ),
    .eng_addr   ( eng_addr  ),
    .eng_cs     ( eng_cs    ),
    .eng_ok     ( eng_ok    ),
    .eng_data   ( eng_data  ),
    .pcm_addr   ( pcm_addr  ),
    .pcm_cs     ( pcm_cs    ),
    .pcm_ok     ( 1'b1      ),
    .pcm_data   ( pcm_data  ),
    .mcu52_addr ( mcu52_addr),
    .mcu52_data ( mcu52_data),
    .mcu54_addr ( mcu54_addr),
    .mcu54_data ( mcu54_data),
    .snd_l      ( snd_l     ),
    .snd_r      ( snd_r     ),
    .debug_bus  ( 8'd0      ),
    .st_dout    ( st_dout   )
);

jtframe_prom #(.AW(8),.SIMFILE("polepos.rom"),.OFFSET(OFSWAV)) u_wave(
    .clk(clk), .cen(1'b1), .data(8'd0), .rd_addr(wave_addr), .wr_addr(8'd0), .we(1'b0), .q(wave_q) );
jtframe_prom #(.AW(14),.SIMFILE("polepos.rom"),.OFFSET(OFSENG)) u_eng(
    .clk(clk), .cen(1'b1), .data(8'd0), .rd_addr(eng_addr), .wr_addr(14'd0), .we(1'b0), .q(eng_data) );
jtframe_prom #(.AW(15),.SIMFILE("polepos.rom"),.OFFSET(OFSPCM)) u_pcm(
    .clk(clk), .cen(1'b1), .data(8'd0), .rd_addr(pcm_addr), .wr_addr(15'd0), .we(1'b0), .q(pcm_data) );
jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS52)) u_rom52(
    .clk(clk), .cen(1'b1), .data(8'd0), .rd_addr(mcu52_addr), .wr_addr(10'd0), .we(1'b0), .q(mcu52_data) );
jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS54)) u_rom54(
    .clk(clk), .cen(1'b1), .data(8'd0), .rd_addr(mcu54_addr), .wr_addr(10'd0), .we(1'b0), .q(mcu54_data) );

endmodule
