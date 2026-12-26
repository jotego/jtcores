/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns / 1ps

// Replays the Z80 side of a MAME polepos run (pole06.lua + mklog.py) into
// jtpole_cus (06XX, 51XX, 53XX, ADC0804, steering and pedals) and
// jtpole_sndcus (52XX, 54XX) and compares with MAME. See README.md
//
// clk runs at the pixel clock (6.144 MHz, pxl_cen always high), so one tick
// of the stimulus file is one clk cycle. MAME's time 0 is the start of
// VBLANK (line 240) with hpos 0, so hdump = tick % 384 and
// vdump = (tick/384 + 240) % 264.
//
// Macros:
//   STIM         stimulus file. STIM.52 and STIM.54 hold the 52XX and 54XX
//                output streams when present
//   COIN_FRAME, STEER_FRAME  phase limits for the report
//   DSWA, DSWB   DIP switches of the MAME run
//   START_FRAME  events before it are applied at once, without waiting. It
//                must come before the MCUs leave reset (frame 242)
//   END_FRAME    last frame replayed
//   STEER_SRC    steering input: 0 dial_x quadrature, 1 D-pad (joystick
//                bits 0-1)
//   STEER_RATE   MAME steering units per frame (D-pad rate)
//   PCM_LAT      extra clk cycles of speech ROM latency
//   SIM_BOOT, SIM_DSW select the short runs (frames 240-300 of play.txt,
//                240-330 of dsw.txt)

module test;

`ifdef SIM_BOOT
    `define STIM "play.txt"
    `define START_FRAME 240
    `define END_FRAME 300
`endif
`ifdef SIM_DSW
    `define STIM "dsw.txt"
    `define START_FRAME 240
    `define END_FRAME 330
    `define COIN_FRAME 300
    `define DSWA 8'h35
    `define DSWB 8'hc6
`endif
`ifndef STIM
    `define STIM "play.txt"
    // coin counter pulses in MAME's run (51XX P port: C-6-E-C-8-C): CC1 at
    // frame 706, CC2 at frame 1706
    `define EXP_CC1 1
    `define EXP_CC2 1
    `define EXP_CC1F 706
    `define EXP_CC2F 1706
`endif
`ifndef EXP_CC1
    `define EXP_CC1 -1
    `define EXP_CC2 -1
    `define EXP_CC1F -1
    `define EXP_CC2F -1
`endif
`ifndef COIN_FRAME
    `define COIN_FRAME 700
`endif
`ifndef STEER_FRAME
    `define STEER_FRAME 1500
`endif
`ifndef DSWA
    `define DSWA 8'hff
`endif
`ifndef DSWB
    `define DSWB 8'h74
`endif
`ifndef START_FRAME
    `define START_FRAME 0
`endif
`ifndef END_FRAME
    `define END_FRAME 1000000
`endif
`ifndef STEER_SRC
    `define STEER_SRC 0
`endif
`ifndef STEER_RATE
    `define STEER_RATE 3
`endif
`ifndef STEER_PER
    `define STEER_PER 6144
`endif
`ifndef PCM_LAT
    `define PCM_LAT 0
`endif

localparam [24:0] OFS51 = 25'h8 + 25'h3F140, OFS53 = 25'h8 + 25'h3F940,
                  OFS52 = 25'h8 + 25'h3F540, OFS54 = 25'h8 + 25'h3FD40,
                  OFSPCM= 25'h8 + 25'h18000;
localparam        FRAME = 384*264, MAXS = 262144;

reg         clk = 0, rst = 1;
reg  [ 8:0] hdump, vdump;
reg  [63:0] tick = 0, tick_set = 0;
reg         jump = 0, ffwd = 0;
reg         cpu_a8 = 0, n06_we = 0, adc_we = 0, adc_rd = 0;
reg  [ 7:0] cpu_dout = 0, ana_y = 0;
reg         iosel = 0, gasel = 0, sb0 = 0;
reg  [ 1:0] dial_x = 0, dpad = 2'b11, coins = 2'b11;
reg         brake_n = 1, gear_n = 1, service = 1, gear_nx = 1,
            gear_lvl = 1, gear_l = 1;
reg  [63:0] gear_t = 0;
reg  [ 7:0] steer_last = 0;
reg         steer_seen = 0;
integer     steer_pend = 0, steer_cnt = 0;
wire [ 7:0] n06_din, adc_dout, mcu51_data, mcu53_data, n06_dout, st_dout;
wire [ 9:0] mcu51_addr, mcu53_addr;
wire [ 1:0] coin_cnt, n06_cs, n06_wr;
wire [15:0] joyana_r1;
wire [ 6:0] joystick1;
wire [ 3:0] coin;
wire        nmi_n, adc_intr_n, lvbl;
// sound customs
wire [14:0] pcm_addr;
wire [ 9:0] mcu52_addr, mcu54_addr;
wire [ 7:0] pcm_q, pcm_data, mcu52_data, mcu54_data;
wire [ 3:0] snd52, snd54_0, snd54_1, snd54_2;
wire        pcm_cs, pcm_ok, snd52_we, snd54_owe, snd54_rwe;
reg  [ 7:0] pcm_dly[0:63];
reg  [14:0] pcm_al;
integer     pcm_age = 0;
integer     n52 = 0, e52 = 0, len52 = 0, n54 = 0, e54 = 0, len54 = 0, j, fdx, m0, m1, f, w, v;
integer     v52[0:MAXS-1], f52[0:MAXS-1], f54[0:MAXS-1];
integer     non0[0:2];
// 54XX histograms: O writes per frame and {out1,out0} value after the write,
// out2 writes per frame, out2 values per 32-frame window
localparam  MAXF = 2048;
integer     mO[0:MAXF*256-1], rO[0:MAXF*256-1], mR[0:MAXF-1], rR[0:MAXF-1],
            mRv[0:MAXF/32*16-1], rRv[0:MAXF/32*16-1];
integer     cmp_o = 0, cmp_r = 0, cmp_w = 0, e54o = 0, e54r = 0, e54w = 0, d54, tol;
reg         len_ok;

// stimulus
integer     fd, nread, frame = 0, phase;
reg  [63:0] ev_t;
integer     ev_k, ev_a, ev_b;
reg         ev_ok;
reg  [ 7:0] ctrl = 0;
integer     rd53_idx = 0;
// results
integer     nrd [0:2], nerr[0:2], nadc[0:2], nadc_err[0:2], nnmi[0:2], nnmi_err[0:2],
            nrdy[0:2], nrdy_err[0:2];
integer     steer_err = 0, steer_rd = 0, steer_max = 0, cc_pulses = 0, cc2_pulses = 0, i, dif, lo, hi,
            cc1_frame = -1, cc2_frame = -1;
reg  [63:0] nmi_t, nmi_used;
reg         nmi_l = 1, cc_l = 0, cc2_l = 0;

assign lvbl      = !(vdump >= 240 || vdump < 16);
assign joyana_r1 = { ana_y, 8'd0 };
assign coin      = { 2'b11, coins };
assign joystick1 = { gear_lvl, brake_n, 3'b111, dpad };
assign pcm_data  = `PCM_LAT==0 ? pcm_q : pcm_dly[`PCM_LAT-1];
assign pcm_ok    = pcm_age > `PCM_LAT;

always #81.380 clk = ~clk;

always @* begin
    hdump = tick % 384;
    vdump = ((tick / 384) + 240) % 264;
end

always @(posedge clk) begin
    tick <= jump ? tick_set : tick + 1'd1;
end

// speech ROM latency: PCM_LAT clk cycles more than jtframe_prom
always @(posedge clk) begin
    pcm_dly[0] <= pcm_q;
    for( j=1; j<64; j=j+1 ) pcm_dly[j] <= pcm_dly[j-1];
    pcm_al  <= pcm_addr;
    pcm_age <= pcm_addr != pcm_al ? 0 : pcm_age + 1;
end

`ifdef STEER_DBG
always @(posedge uut.st_clk) if( frame>=1498 && frame<1504 ) $display("st_clk rise frame %0d dir %b pend %0d dpad %b", frame, uut.st_dir, uut.u_steer.pend, dpad);
always @(dpad) $display("dpad %b at frame %0d", dpad, frame);
`endif
// MAME's PORT_TOGGLE fields take a programmatic change one frame late
always @(posedge clk) if( tick >= gear_t ) gear_n <= gear_nx;
// the core sees the JTFRAME_LEVER level: each press flips it (Toggle mode,
// as MAME's PORT_TOGGLE). Flipped as soon as pressed to keep MAME's timing
always @(posedge clk) begin
    gear_l <= gear_n;
    if( gear_l && !gear_n ) gear_lvl <= ~gear_lvl;
end

// NMI edges and coin counter
always @(posedge clk) begin
    nmi_l <= nmi_n;
    if( nmi_l && !nmi_n ) begin
        if( nmi_t != nmi_used && tick > 4 ) begin
            // an edge that no MAME NMI entry claimed
            nnmi_err[phase] = nnmi_err[phase] + 1;
            if( nnmi_err[phase] < 6 ) $display("NMI at tick %0d not seen in MAME (frame %0d)", nmi_t, frame);
        end
        nmi_t <= tick;
    end
    cc_l <= coin_cnt[0];
    if( coin_cnt[0] && !cc_l && !rst && tick > 16 ) begin
        cc_pulses = cc_pulses + 1;
        if( cc1_frame<0 ) cc1_frame = frame;
        $display("coin counter 1 pulse at frame %0d", frame);
    end
    cc2_l <= coin_cnt[1];
    if( coin_cnt[1] && !cc2_l && !rst && tick > 16 ) begin
        cc2_pulses = cc2_pulses + 1;
        if( cc2_frame<0 ) cc2_frame = frame;
        $display("coin counter 2 pulse at frame %0d", frame);
    end
end

// steering quadrature for STEER_SRC=0. MAME's dial increments to the right,
// which is jtframe_dial's decrement sequence
always @(posedge clk) begin
    steer_cnt = steer_cnt + 1;
    if( steer_cnt >= 1024 && steer_pend != 0 ) begin
        steer_cnt = 0;
        if( steer_pend > 0 ) begin
            case( dial_x )
                2'b00: dial_x <= 2'b10; 2'b10: dial_x <= 2'b11;
                2'b11: dial_x <= 2'b01; 2'b01: dial_x <= 2'b00;
            endcase
            steer_pend = steer_pend - 1;
        end else begin
            case( dial_x )
                2'b00: dial_x <= 2'b01; 2'b01: dial_x <= 2'b11;
                2'b11: dial_x <= 2'b10; 2'b10: dial_x <= 2'b00;
            endcase
            steer_pend = steer_pend + 1;
        end
    end
end

// 52XX output stream, in write order. 54XX outputs, as histograms per frame
// (the 54XX noise loops run from the command arrival time, which differs by
// a fraction of an instruction from MAME's, so the stream order can slip)
always @(posedge clk) begin
    if( snd52_we && len52!=0 ) begin
        if( n52 < len52 && snd52 != v52[n52][3:0] ) begin
            e52 = e52 + 1;
            if( e52 < 6 ) $display("52XX write %0d: %X, MAME %X (frame %0d)", n52+1, snd52, v52[n52], f52[n52]);
        end
        n52 = n52 + 1;
    end
`ifdef DUMP54
    if( snd54_owe ) $display("D54 0 %X %X %0d %0d", snd54_0, snd54_1, frame, tick);
    if( snd54_rwe ) $display("D54 1 %X %0d %0d", snd54_2, frame, tick);
`endif
    if( (snd54_owe || snd54_rwe) && frame < MAXF ) begin
        n54 = n54 + 1;
        if( snd54_owe ) rO[frame*256+{snd54_1,snd54_0}] = rO[frame*256+{snd54_1,snd54_0}] + 1;
        if( snd54_rwe ) begin
            rR[frame] = rR[frame] + 1;
            rRv[(frame/32)*16+snd54_2] = rRv[(frame/32)*16+snd54_2] + 1;
        end
    end
end

task read_event;
    begin
        nread = $fscanf(fd, "%d %d %d %d\n", ev_t, ev_k, ev_a, ev_b);
        ev_ok = nread == 4;
    end
endtask

// expected stream length when the replay stops after frame f: writes of
// frame f may or may not have happened, and MAME stops its MCUs at the end of
// a scheduler time slice, a few writes off
task check_len(input integer n, input integer len, input integer last_frame, input integer which);
    begin
        lo = 0; hi = 0;
        for( j=0; j<len; j=j+1 ) begin
            if( (which==52 ? f52[j] : f54[j]) <  last_frame ) lo = lo + 1;
            if( (which==52 ? f52[j] : f54[j]) <= last_frame ) hi = hi + 1;
        end
        if( n < lo-8 || n > hi+8 ) begin
            len_ok = 0;
            $display("%0dXX stream length %0d, expected %0d to %0d", which, n, lo, hi);
        end
    end
endtask

initial begin
    for( i=0; i<3; i=i+1 ) begin
        nrd[i]=0; nerr[i]=0; nadc[i]=0; nadc_err[i]=0; nnmi[i]=0; nnmi_err[i]=0;
        nrdy[i]=0; nrdy_err[i]=0; non0[i]=0;
    end
    nmi_t = 0; nmi_used = 0; phase = 0; len_ok = 1;
    fdx = $fopen({`STIM, ".52"}, "r");
    if( fdx!=0 ) begin
        while( $fscanf(fdx, "%d %d\n", v52[len52], f52[len52])==2 ) len52 = len52 + 1;
        $fclose(fdx);
    end
    fdx = $fopen({`STIM, ".54"}, "r");
    if( fdx!=0 ) begin
        for( j=0; j<MAXF*256; j=j+1 ) begin mO[j]=0; rO[j]=0; end
        for( j=0; j<MAXF; j=j+1 ) begin mR[j]=0; rR[j]=0; end
        for( j=0; j<MAXF/32*16; j=j+1 ) begin mRv[j]=0; rRv[j]=0; end
        m0 = 0; m1 = 0;
        while( $fscanf(fdx, "%d %d %d %d\n", ev_k, ev_a, v, f)==4 ) begin
            f54[len54] = f;
            if( v!=0 ) begin   // coverage of the reference
                if( ev_k==1 ) non0[2] = non0[2] + 1;
                else non0[ev_a] = non0[ev_a] + 1;
            end
            if( f < MAXF ) begin
                if( ev_k==0 ) begin
                    if( ev_a==0 ) m0 = v; else m1 = v;
                    mO[f*256+m1*16+m0] = mO[f*256+m1*16+m0] + 1;
                end else begin
                    mR[f] = mR[f] + 1;
                    mRv[(f/32)*16+v] = mRv[(f/32)*16+v] + 1;
                end
            end
            len54 = len54 + 1;
        end
        $fclose(fdx);
    end
    fd = $fopen(`STIM, "r");
    if( fd==0 ) begin
        $display("FAIL: cannot open %s", `STIM);
        $finish;
    end
    read_event;
    repeat(4) @(posedge clk);
    rst = 0;
    while( ev_ok && frame < `END_FRAME ) begin
        if( frame < `START_FRAME ) begin
            @(posedge clk); #1;
        end else begin
            if( !ffwd && `START_FRAME > 0 ) begin
                // fast forward to the first event of START_FRAME
                tick_set = ev_t - 1;
                jump = 1;
                @(posedge clk); #1;
                jump = 0;
                ffwd = 1;
            end
            while( tick < ev_t ) begin
                @(posedge clk);
                #1;
            end
        end
        phase = frame < `COIN_FRAME ? 0 : frame < `STEER_FRAME ? 1 : 2;
        case( ev_k )
            0: begin    // 06XX write
                cpu_a8   = ev_a[0];
                cpu_dout = ev_b[7:0];
                n06_we   = 1;
                if( ev_a[0] ) ctrl = ev_b[7:0];
                if( ev_a[0] && ev_b[7:0]==8'h72 ) rd53_idx = 0;
                @(posedge clk); #1;
                n06_we   = 0;
            end
            1: if( frame >= `START_FRAME ) begin    // 06XX read
                cpu_a8 = ev_a[0];
                #1;
                if( phase==2 && !ev_a[0] && ctrl==8'h72 && rd53_idx==0 ) begin
                    // 53XX steering count: within a few units of MAME
                    dif = $signed({1'b0,n06_din}) - ev_b;
                    if( dif > 127 ) dif = dif - 256;
                    if( dif < -127 ) dif = dif + 256;
                    steer_rd = steer_rd + 1;
`ifdef STEER_DBG
                    $display("STEER frame %0d rtl %02X mame %02X", frame, n06_din, ev_b);
`endif
                    if( dif > steer_max ) steer_max = dif;
                    if( -dif > steer_max ) steer_max = -dif;
                    if( dif > 4 || dif < -4 ) begin
                        steer_err = steer_err + 1;
                        if( steer_err < 6 ) $display("steering count %02X, MAME %02X (frame %0d)", n06_din, ev_b, frame);
                    end
                end else begin
                    nrd[phase] = nrd[phase] + 1;
                    if( n06_din !== ev_b[7:0] ) begin
                        nerr[phase] = nerr[phase] + 1;
                        if( nerr[phase] < 11 )
                            $display("read %s ctrl=%02X got %02X, MAME %02X (frame %0d tick %0d)",
                                ev_a[0] ? "9100" : "9000", ctrl, n06_din, ev_b, frame, tick);
                    end
                end
                if( !ev_a[0] && ctrl==8'h72 ) rd53_idx = rd53_idx + 1;
            end
            2: begin    // LS259
                case( ev_a )
                    1: iosel = ev_b[0];
                    3: gasel = ev_b[0];
                    6: sb0   = ev_b[0];
                    default:;
                endcase
            end
            3: begin
                adc_we = 1;
                @(posedge clk); #1;
                adc_we = 0;
            end
            4: if( frame >= `START_FRAME ) begin
                nadc[phase] = nadc[phase] + 1;
                if( adc_dout !== ev_b[7:0] ) begin
                    nadc_err[phase] = nadc_err[phase] + 1;
                    if( nadc_err[phase] < 6 ) $display("ADC %02X, MAME %02X (frame %0d)", adc_dout, ev_b, frame);
                end
                adc_rd = 1;
                @(posedge clk); #1;
                adc_rd = 0;
            end
            5: if( frame >= `START_FRAME ) begin    // NMI entry: the edge must be 11 to 40 Z80 cycles earlier
                nnmi[phase] = nnmi[phase] + 1;
`ifdef NMI_HIST
                $display("NMIDIFF %0d %0d %0d", ev_t-nmi_t, ctrl, frame);
`endif
                if( nmi_t == nmi_used || ev_t - nmi_t > 80 || ev_t - nmi_t < 22 ) begin
                    nnmi_err[phase] = nnmi_err[phase] + 1;
                    if( nnmi_err[phase] < 6 ) $display("MAME NMI entry at tick %0d, last edge at %0d (frame %0d)", ev_t, nmi_t, frame);
                end
                nmi_used = nmi_t;
            end
            6: case( ev_a )
                0: coins[0] = ~ev_b[0];
                1: ana_y    = ev_b==0 ? 8'd0 : 8'h80; // 0x90 is full scale
                2: begin
                    case( `STEER_SRC )
                        0: steer_pend = steer_pend + $signed(ev_b[7:0] - steer_last);
                        1: dpad = $signed(ev_b[7:0] - steer_last) > 0 ? 2'b10 :
                                  $signed(ev_b[7:0] - steer_last) < 0 ? 2'b01 : 2'b11;
                    endcase
                    steer_last = ev_b[7:0];
                    steer_seen = 1;
                end
                3: brake_n  = ~ev_b[0];
                4: coins[1] = ~ev_b[0];
                5: service  = ~ev_b[0];
                6: begin
                    gear_nx = ~ev_b[0];
                    gear_t  = ev_t + FRAME;
                end
                default:;
            endcase
            7: begin
                frame = ev_a;
                // the D-pad is released after a frame without steering
                if( !steer_seen ) dpad = 2'b11;
                steer_seen = 0;
            end
            8: if( frame >= `START_FRAME ) begin   // READY bit 3: ADC /INTR
                nrdy[phase] = nrdy[phase] + 1;
                if( adc_intr_n !== ev_b[3] ) begin
                    nrdy_err[phase] = nrdy_err[phase] + 1;
                    if( nrdy_err[phase] < 6 ) $display("READY bit 3 %b, MAME %b (frame %0d tick %0d)", adc_intr_n, ev_b[3], frame, tick);
                end
            end
            default:;
        endcase
        read_event;
    end
    $display("frames %0d, steering source %0d", frame, `STEER_SRC);
    for( i=0; i<3; i=i+1 )
        $display("phase %0d: reads %0d errors %0d, ADC %0d errors %0d, READY %0d errors %0d, NMI %0d errors %0d",
            i, nrd[i], nerr[i], nadc[i], nadc_err[i], nrdy[i], nrdy_err[i], nnmi[i], nnmi_err[i]);
    $display("steering reads %0d, off by more than 4: %0d, largest difference %0d", steer_rd, steer_err, steer_max);
    $display("coin counter pulses %0d and %0d", cc_pulses, cc2_pulses);
    if( !ev_ok && `EXP_CC1 >= 0 && (cc_pulses != `EXP_CC1 || cc2_pulses != `EXP_CC2 ||
        cc1_frame < `EXP_CC1F-1 || cc1_frame > `EXP_CC1F+1 || cc2_frame < `EXP_CC2F-1 || cc2_frame > `EXP_CC2F+1) ) begin
        len_ok = 0;
        $display("coin counter pulses differ from MAME's %0d and %0d at frames %0d and %0d", `EXP_CC1, `EXP_CC2, `EXP_CC1F, `EXP_CC2F);
    end
    if( len52!=0 ) begin
        check_len(n52, len52, frame, 52);
        $display("52XX writes %0d (MAME %0d), errors %0d", n52, len52, e52);
    end
    if( len54!=0 ) begin
        check_len(n54, len54, frame, 54);
        // whole frames replayed: START_FRAME+1 to the last one but one
        for( f=`START_FRAME+1; f<frame && f<MAXF; f=f+1 ) begin
            for( j=0; j<256; j=j+1 ) begin
                d54 = mO[f*256+j] - rO[f*256+j];
                if( mO[f*256+j]!=0 || rO[f*256+j]!=0 ) cmp_o = cmp_o + 1;
                if( d54 > 3 || d54 < -3 ) begin
                    e54o = e54o + 1;
                    if( e54o < 6 ) $display("54XX frame %0d: %0d O writes leave out1,out0=%X,%X, MAME %0d",
                        f, rO[f*256+j], j/16, j%16, mO[f*256+j]);
                end
            end
            d54 = mR[f] - rR[f];
            cmp_r = cmp_r + 1;
            if( d54 > 3 || d54 < -3 ) begin
                e54r = e54r + 1;
                if( e54r < 6 ) $display("54XX frame %0d: %0d out2 writes, MAME %0d", f, rR[f], mR[f]);
            end
        end
        // out2 values per 32-frame window, within 10% + 8 (the type C square
        // wave starts from the command arrival time)
        for( w=(`START_FRAME+31)/32; w < frame/32 && w < MAXF/32; w=w+1 )
            for( j=0; j<16; j=j+1 ) begin
                d54 = mRv[w*16+j] - rRv[w*16+j];
                tol = 8 + mRv[w*16+j]/10;
                if( mRv[w*16+j]!=0 || rRv[w*16+j]!=0 ) cmp_w = cmp_w + 1;
                if( d54 > tol || d54 < -tol ) begin
                    e54w = e54w + 1;
                    if( e54w < 6 ) $display("54XX frames %0d-%0d: out2=%X written %0d times, MAME %0d",
                        w*32, w*32+31, j, rRv[w*16+j], mRv[w*16+j]);
                end
            end
        e54 = e54o + e54r + e54w;
        $display("54XX writes %0d (MAME %0d); O histogram cells %0d errors %0d, out2 frames %0d errors %0d, out2 windows %0d errors %0d",
            n54, len54, cmp_o, e54o, cmp_r, e54r, cmp_w, e54w);
        $display("54XX non-zero writes in MAME: out0 %0d, out1 %0d, out2 %0d", non0[0], non0[1], non0[2]);
    end
    if( nerr[0]==0 && nerr[1]==0 && nerr[2]==0 && nadc_err[0]==0 && nadc_err[1]==0 && nadc_err[2]==0
        && nrdy_err[0]==0 && nrdy_err[1]==0 && nrdy_err[2]==0
        && nnmi_err[0]==0 && nnmi_err[1]==0 && nnmi_err[2]==0 && steer_err==0 && e52==0 && e54==0
        && len_ok && (frame < `COIN_FRAME+60 || cc_pulses>0) )
        $display("PASS");
    else
        $display("FAIL");
    $finish;
end

jtpole_cus #(.STEER_PERIOD(`STEER_PER),.STEER_DPAD(FRAME/`STEER_RATE)) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( 1'b1      ),
    .hdump      ( hdump     ),
    .lvbl       ( lvbl      ),
    .dip_pause  ( 1'b1      ),
    .iosel      ( iosel     ),
    .gasel      ( gasel     ),
    .sb0        ( sb0       ),
    .cpu_a8     ( cpu_a8    ),
    .n06_we     ( n06_we    ),
    .cpu_dout   ( cpu_dout  ),
    .n06_din    ( n06_din   ),
    .nmi_n      ( nmi_n     ),
    .adc_we     ( adc_we    ),
    .adc_rd     ( adc_rd    ),
    .adc_dout   ( adc_dout  ),
    .adc_intr_n ( adc_intr_n),
    .joystick1  ( joystick1 ),
    .coin       ( coin      ),
    .service    ( service   ),
    .dip_test   ( 1'b1      ),
    .dial_x     ( dial_x    ),
    .triggers   ( 16'd0     ),
    .joyana_r1  ( joyana_r1 ),
    .dipsw      ( {8'hff, `DSWB, `DSWA} ),
    .coin_cnt   ( coin_cnt  ),
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    .mcu51_addr ( mcu51_addr),
    .mcu51_data ( mcu51_data),
    .mcu53_addr ( mcu53_addr),
    .mcu53_data ( mcu53_data),
    .debug_bus  ( 8'd0      ),
    .st_dout    ( st_dout   )
);

jtpole_sndcus uut_snd(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( 1'b1      ),
    .hdump      ( hdump     ),
    .iosel      ( iosel     ),
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    .pcm_addr   ( pcm_addr  ),
    .pcm_cs     ( pcm_cs    ),
    .pcm_ok     ( pcm_ok    ),
    .pcm_data   ( pcm_data  ),
    .mcu52_addr ( mcu52_addr),
    .mcu52_data ( mcu52_data),
    .mcu54_addr ( mcu54_addr),
    .mcu54_data ( mcu54_data),
    .snd52      ( snd52     ),
    .snd54_0    ( snd54_0   ),
    .snd54_1    ( snd54_1   ),
    .snd54_2    ( snd54_2   ),
    .snd52_we   ( snd52_we  ),
    .snd54_owe  ( snd54_owe ),
    .snd54_rwe  ( snd54_rwe )
);

jtframe_prom #(.AW(15),.SIMFILE("polepos.rom"),.OFFSET(OFSPCM)) u_pcm(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( pcm_addr  ),
    .wr_addr    ( 15'd0     ),
    .we         ( 1'b0      ),
    .q          ( pcm_q     )
);

jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS52)) u_rom52(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( mcu52_addr),
    .wr_addr    ( 10'd0     ),
    .we         ( 1'b0      ),
    .q          ( mcu52_data)
);

jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS54)) u_rom54(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( mcu54_addr),
    .wr_addr    ( 10'd0     ),
    .we         ( 1'b0      ),
    .q          ( mcu54_data)
);

jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS51)) u_rom51(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( mcu51_addr),
    .wr_addr    ( 10'd0     ),
    .we         ( 1'b0      ),
    .q          ( mcu51_data)
);

jtframe_prom #(.AW(10),.SIMFILE("polepos.rom"),.OFFSET(OFS53)) u_rom53(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( mcu53_addr),
    .wr_addr    ( 10'd0     ),
    .we         ( 1'b0      ),
    .q          ( mcu53_data)
);

endmodule
