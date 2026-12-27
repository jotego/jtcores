/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Analogue model of the sound circuits, relative to VREF (2 V). See doc/sound.md

module jtpole_snd_ana(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 8:0] hdump,
    // WSG
    input      [ 3:0] gain1, gain2, gain3, gain4,
    input      [ 3:0] sel,
    input      [ 3:0] wave,
    // 52XX/54XX DAC inputs
    input      [ 3:0] snd52,
    input      [ 3:0] snd54_0,
    input      [ 3:0] snd54_1,
    input      [ 3:0] snd54_2,
    // engine
    input      [ 7:0] eng_dac,
    input      [ 2:0] eng_gain,
    input             eng_en,
    // output amplifiers, 1 V = 8192
    output reg signed [15:0] sound1, sound2, sound3, sound4,
    // internal nodes, for tests. 1 V = 8192
    output reg signed [15:0] node1, node2, node3, node4,
    output reg signed [15:0] engsnd,
    output reg signed [15:0] chanl1, chanl2, chanl3, chanl4
);

localparam QC=24, QS=21, QN=20;
localparam [10:0] GS_CHANL = 11'd1064;  // 470 ohm + 4051, see doc/sndcoef.py
localparam [15:0] K_LOAD   = 16'd853;   // dt/(10k C), Q16
localparam [ 3:0] JOBS     = 4'd14;

// MAC jobs
reg  signed [26:0] x1[0:7], x2[0:7], y1[0:7], y2[0:7];
reg  signed [26:0] xe, ye0, ye1, ye2, ych1, ych2, ych3, ych4, es, xin, bsel;
reg  signed [26:0] a_r, b_r, vdac, ysat, ynode1, ynode2, ynode3, ynode4;
reg  signed [53:0] p_r;
reg  signed [55:0] acc, acc_rnd;
reg  signed [25:0] dac_ch1, dac_ch2, dac_ch3, dac_sp;
reg         [ 3:0] job, k, nsteps, in52, in540, in541, in542;
reg         [ 2:0] eslot;
reg                busy, v1, v2, f1, f2, en_l, rnd, sto;
wire        [ 6:0] op;
wire signed [26:0] coef, eng_v, vmax, vmin, yrnd;
wire signed [25:0] lut_ch1, lut_ch2, lut_ch3, lut_sp;
wire               tick, clip;
integer            i;
// WSG nodes
reg  signed [25:0] y_1, y_2, y_3, y_4, vs, vx, yni;
reg  signed [40:0] num;
reg         [11:0] den;
reg         [39:0] rem;
reg         [23:0] quo;
reg         [ 2:0] nst;
reg         [ 4:0] dbit;
reg         [ 3:0] ns;
reg         [10:0] gs;
reg         [ 3:0] gl1, gl2, gl3, gl4, wl, sl;
reg         [15:0] kni, ma_r;
reg  signed [26:0] mb_r;
reg  signed [43:0] np_r, dyacc;
wire        [ 9:0] g1, g2, g3, g4;
wire        [15:0] k1, k2, k3, k4;
wire signed [25:0] wave_v, chsel, dy;
wire        [10:0] wave_g;
wire signed [40:0] num_abs;
wire signed [43:0] dy_rnd;
wire        [39:0] dsh;
wire               sub;

assign tick    = pxl_cen && hdump[4:0]==5'd16;
assign op      = { job, k[2:0] };
assign clip    = job!=4'd7 && job!=4'd9;   // CHANL4 first half and ENGSND do not clip
assign yrnd    = acc_rnd[QC+26:QC];
assign sub     = pxl_cen && hdump[2:0]==3'd0;
assign chsel   = sl[1:0]==2'd0 ? ych1[26:1] : sl[1:0]==2'd1 ? ych2[26:1] :
                 sl[1:0]==2'd2 ? ych3[26:1] : ych4[26:1];
assign num_abs = num[40] ? -num : num;
assign dsh     = {28'd0,den} << dbit;
assign dy_rnd  = dyacc[43] ? dyacc + 44'sd65535 : dyacc;
assign dy      = dy_rnd[41:16];

function signed [15:0] sat16(input signed [26:0] a);
    sat16 = a > 27'sd32767 ? 16'h7fff : a < -27'sd32768 ? 16'h8000 : a[15:0];
endfunction

// ---------------- MAC jobs ----------------
// number of products per job
always @* begin
    case( job )
        4'd0:                   nsteps = 4'd1;
        4'd9, 4'd10, 4'd11,
        4'd12, 4'd13:           nsteps = 4'd3;
        default:                nsteps = 4'd5;
    endcase
end

// filter input of each job and multiplier operand
always @* begin
    case( job )
        4'd1, 4'd2, 4'd3: xin = xe;
        4'd4:             xin = { dac_ch1, 1'b0 };   // CHANL1 = 54XX out2
        4'd5:             xin = { dac_ch2, 1'b0 };   // CHANL2 = 54XX out1
        4'd6:             xin = { dac_ch3, 1'b0 };   // CHANL3 = 54XX out0
        4'd7:             xin = { dac_sp,  1'b0 };   // CHANL4 = 52XX
        default:          xin = y1[6];              // job 8 takes job 7
    endcase
    case( job )
        4'd0:    bsel = vdac;
        4'd9:    bsel = k==4'd0 ? ye0 : k==4'd1 ? ye1 : ye2;
        4'd10:   bsel = k==4'd2 ? es : ynode1;
        4'd11:   bsel = k==4'd2 ? es : ynode2;
        4'd12:   bsel = k==4'd2 ? es : ynode3;
        4'd13:   bsel = k==4'd2 ? es : ynode4;
        default: case( k )
            4'd0:    bsel = xin;
            4'd1:    bsel = x1[job[2:0]-3'd1];
            4'd2:    bsel = x2[job[2:0]-3'd1];
            4'd3:    bsel = y1[job[2:0]-3'd1];
            default: bsel = y2[job[2:0]-3'd1];
        endcase
    endcase
end

// result clipping
always @* begin
    if( clip && yrnd > vmax )      ysat = vmax;
    else if( clip && yrnd < vmin ) ysat = vmin;
    else                           ysat = yrnd;
end

// sequencer: issue nsteps products, wait for the pipeline, round, store
always @(posedge clk) begin
    if( rst ) begin
        busy   <= 0;
        rnd    <= 0;
        sto    <= 0;
        job    <= 0;
        k      <= 0;
        eslot  <= 0;
        en_l   <= 0;
        vdac   <= 0;
        in52   <= 0;
        in540  <= 0;
        in541  <= 0;
        in542  <= 0;
        dac_ch1<= 0;
        dac_ch2<= 0;
        dac_ch3<= 0;
        dac_sp <= 0;
        ynode1 <= 0;
        ynode2 <= 0;
        ynode3 <= 0;
        ynode4 <= 0;
    end else begin
        rnd <= 0;
        sto <= 0;
        if( tick && !busy ) begin
            // sample the inputs of this period
            busy   <= 1;
            job    <= 0;
            k      <= 0;
            eslot  <= eng_gain;
            en_l   <= eng_en;
            vdac   <= eng_v;
            in52   <= snd52;
            in540  <= snd54_0;
            in541  <= snd54_1;
            in542  <= snd54_2;
            ynode1 <= { y_1, 1'b0 };
            ynode2 <= { y_2, 1'b0 };
            ynode3 <= { y_3, 1'b0 };
            ynode4 <= { y_4, 1'b0 };
        end
        dac_ch1 <= lut_ch1;
        dac_ch2 <= lut_ch2;
        dac_ch3 <= lut_ch3;
        dac_sp  <= lut_sp;
        if( busy ) begin
            // k: nsteps products, then the pipeline latency, round, store
            if( k == nsteps+4'd2 ) rnd <= 1;
            if( k == nsteps+4'd3 ) sto <= 1;
            if( k == nsteps+4'd4 ) begin
                k   <= 0;
                job <= job + 4'd1;
                if( job==JOBS-4'd1 ) busy <= 0;
            end else begin
                k <= k + 4'd1;
            end
        end
    end
end

// pipelined multiply-accumulate
always @(posedge clk) begin
    if( rst ) begin
        a_r     <= 0;
        b_r     <= 0;
        p_r     <= 0;
        acc     <= 0;
        acc_rnd <= 0;
        v1      <= 0;
        v2      <= 0;
        f1      <= 0;
        f2      <= 0;
    end else begin
        a_r <= coef;
        b_r <= bsel;
        v1  <= busy && k < nsteps;
        f1  <= k==4'd0;
        p_r <= a_r * b_r;
        v2  <= v1;
        f2  <= f1;
        if( v2 ) acc <= f2 ? { {2{p_r[53]}}, p_r } : acc + { {2{p_r[53]}}, p_r };
        // truncation towards zero
        if( rnd ) acc_rnd <= acc[55] ? acc + 56'sd16777215 : acc;
    end
end

always @(posedge clk) begin
    if( rst ) begin
        xe     <= 0;
        es     <= 0;
        ye0    <= 0;
        ye1    <= 0;
        ye2    <= 0;
        ych1   <= 0;
        ych2   <= 0;
        ych3   <= 0;
        ych4   <= 0;
        sound1 <= 0;
        sound2 <= 0;
        sound3 <= 0;
        sound4 <= 0;
        for( i=0; i<8; i=i+1 ) begin
            x1[i] <= 0;
            x2[i] <= 0;
            y1[i] <= 0;
            y2[i] <= 0;
        end
    end else if( sto ) begin
        case( job )
            4'd0:  xe <= ysat;
            4'd9:  es <= en_l ? ysat : 27'sd0;
            4'd10: sound1 <= sat16( ysat >>> (QS-13) );
            4'd11: sound2 <= sat16( ysat >>> (QS-13) );
            4'd12: sound3 <= sat16( ysat >>> (QS-13) );
            4'd13: sound4 <= sat16( ysat >>> (QS-13) );
            default: begin
                x2[job[2:0]-3'd1] <= x1[job[2:0]-3'd1];
                x1[job[2:0]-3'd1] <= xin;
                y2[job[2:0]-3'd1] <= y1[job[2:0]-3'd1];
                y1[job[2:0]-3'd1] <= ysat;
                case( job )
                    4'd1: ye0  <= ysat;
                    4'd2: ye1  <= ysat;
                    4'd3: ye2  <= ysat;
                    4'd4: ych1 <= ysat;
                    4'd5: ych2 <= ysat;
                    4'd6: ych3 <= ysat;
                    4'd8: ych4 <= ysat;
                    default:;
                endcase
            end
        endcase
    end
end

always @(posedge clk) begin
    engsnd <= sat16( es   >>> (QS-13) );
    chanl1 <= sat16( ych1 >>> (QS-13) );
    chanl2 <= sat16( ych2 >>> (QS-13) );
    chanl3 <= sat16( ych3 >>> (QS-13) );
    chanl4 <= sat16( ych4 >>> (QS-13) );
    node1  <= sat16( $signed({y_1[25], y_1}) >>> (QN-13) );
    node2  <= sat16( $signed({y_2[25], y_2}) >>> (QN-13) );
    node3  <= sat16( $signed({y_3[25], y_3}) >>> (QN-13) );
    node4  <= sat16( $signed({y_4[25], y_4}) >>> (QN-13) );
end

// ---------------- WSG nodes ----------------
always @* begin
    case( ns[3:1] )
        3'd1:    begin kni = k2; yni = y_2; end
        3'd2:    begin kni = k3; yni = y_3; end
        3'd3:    begin kni = k4; yni = y_4; end
        default: begin kni = k1; yni = y_1; end
    endcase
end

// nst: 0 idle, 5 inputs, 1 weighted sum, 2 division, 3 Vx sign, 4 node update.
// Multiplier: operands registered (ma_r, mb_r), product registered (np_r)
always @(posedge clk) begin
    if( rst ) begin
        nst   <= 0;
        ns    <= 0;
        num   <= 0;
        den   <= 0;
        gs    <= 0;
        vs    <= 0;
        vx    <= 0;
        rem   <= 0;
        quo   <= 0;
        dbit  <= 0;
        ma_r  <= 0;
        mb_r  <= 0;
        np_r  <= 0;
        dyacc <= 0;
        y_1   <= 0;
        y_2   <= 0;
        y_3   <= 0;
        y_4   <= 0;
        gl1   <= 0;
        gl2   <= 0;
        gl3   <= 0;
        gl4   <= 0;
        wl    <= 0;
        sl    <= 0;
    end else begin
        np_r <= $signed({1'b0, ma_r}) * mb_r;
        case( nst )
            3'd0: if( sub ) begin
                // the voice outputs of this step
                gl1 <= gain1;
                gl2 <= gain2;
                gl3 <= gain3;
                gl4 <= gain4;
                wl  <= wave;
                sl  <= sel;
                nst <= 3'd5;
            end
            3'd5: begin
                vs  <= sl[3] ? chsel : wave_v;
                gs  <= sl[3] ? GS_CHANL : wave_g;
                den <= (sl[3] ? {1'b0,GS_CHANL} : {1'b0,wave_g}) +
                       {2'd0,g1} + {2'd0,g2} + {2'd0,g3} + {2'd0,g4};
                num <= 0;
                ns  <= 0;
                nst <= 3'd1;
            end
            3'd1: begin
                // num = gs vs + sum gi yi: five products, two cycles of latency
                case( ns )
                    4'd0: begin ma_r <= {5'd0, gs}; mb_r <= {vs[25],  vs }; end
                    4'd1: begin ma_r <= {6'd0, g1}; mb_r <= {y_1[25], y_1}; end
                    4'd2: begin ma_r <= {6'd0, g2}; mb_r <= {y_2[25], y_2}; end
                    4'd3: begin ma_r <= {6'd0, g3}; mb_r <= {y_3[25], y_3}; end
                    4'd4: begin ma_r <= {6'd0, g4}; mb_r <= {y_4[25], y_4}; end
                    default:;
                endcase
                if( ns>=4'd2 && ns<=4'd6 ) num <= num + np_r[40:0];
                ns <= ns + 4'd1;
                if( ns==4'd6 ) begin
                    nst  <= 3'd2;
                    dbit <= 5'd23;
                    quo  <= 0;
                    ns   <= 0;
                end
            end
            3'd2: begin
                // |Vx| < 8 V = 2^23 in Q20: 24 quotient bits
                if( ns==4'd0 ) begin
                    rem <= num_abs[39:0];
                    ns  <= 4'd1;
                end else begin
                    if( rem >= dsh ) begin
                        rem <= rem - dsh;
                        quo[dbit] <= 1;
                    end
                    dbit <= dbit - 5'd1;
                    if( dbit==5'd0 ) begin
                        nst <= 3'd3;
                        ns  <= 0;
                    end
                end
            end
            3'd3: begin
                vx  <= num[40] ? -$signed({2'd0,quo}) : $signed({2'd0,quo});
                nst <= 3'd4;
            end
            3'd4: begin
                // per node: k (vx - y) - k_load y. Products issued at ns = 2n
                // and 2n+1, accumulated at 2n+2 and 2n+3, node written at 2n+4
                if( ns < 4'd8 ) begin
                    ma_r <= ns[0] ? K_LOAD : kni;
                    mb_r <= ns[0] ? {yni[25], yni} : {vx[25], vx} - {yni[25], yni};
                end
                if( ns>=4'd2 && ns<=4'd9 ) begin
                    if( !ns[0] ) dyacc <= np_r;
                    else         dyacc <= dyacc - np_r;
                end
                if( ns>=4'd4 && !ns[0] ) begin
                    case( ns[3:1] )
                        3'd2:    y_1 <= y_1 + dy;
                        3'd3:    y_2 <= y_2 + dy;
                        3'd4:    y_3 <= y_3 + dy;
                        default: y_4 <= y_4 + dy;
                    endcase
                end
                ns <= ns + 4'd1;
                if( ns==4'd10 ) nst <= 3'd0;
            end
            default: nst <= 3'd0;
        endcase
    end
end

jtpole_sndcoef u_coef(
    .op         ( op        ),
    .eng_slot   ( eslot     ),
    .coef       ( coef      ),
    .eng_code   ( eng_dac   ),
    .eng_v      ( eng_v     ),
    .vmax       ( vmax      ),
    .vmin       ( vmin      )
);

jtpole_sndlut u_ch1(
    .n          ( in542     ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       ( lut_ch1   ),
    .sp_v       (           ),
    .gain_g     (           ),
    .gain_k     (           )
);

jtpole_sndlut u_ch2(
    .n          ( in541     ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       ( lut_ch2   ),
    .sp_v       (           ),
    .gain_g     (           ),
    .gain_k     (           )
);

jtpole_sndlut u_ch3(
    .n          ( in540     ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       ( lut_ch3   ),
    .sp_v       (           ),
    .gain_g     (           ),
    .gain_k     (           )
);

jtpole_sndlut u_sp(
    .n          ( in52      ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       (           ),
    .sp_v       ( lut_sp    ),
    .gain_g     (           ),
    .gain_k     (           )
);

jtpole_sndlut u_wave(
    .n          ( wl        ),
    .wave_v     ( wave_v    ),
    .wave_g     ( wave_g    ),
    .ch_v       (           ),
    .sp_v       (           ),
    .gain_g     (           ),
    .gain_k     (           )
);

jtpole_sndlut u_g1(
    .n          ( gl1       ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       (           ),
    .sp_v       (           ),
    .gain_g     ( g1        ),
    .gain_k     ( k1        )
);

jtpole_sndlut u_g2(
    .n          ( gl2       ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       (           ),
    .sp_v       (           ),
    .gain_g     ( g2        ),
    .gain_k     ( k2        )
);

jtpole_sndlut u_g3(
    .n          ( gl3       ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       (           ),
    .sp_v       (           ),
    .gain_g     ( g3        ),
    .gain_k     ( k3        )
);

jtpole_sndlut u_g4(
    .n          ( gl4       ),
    .wave_v     (           ),
    .wave_g     (           ),
    .ch_v       (           ),
    .sp_v       (           ),
    .gain_g     ( g4        ),
    .gain_k     ( k4        )
);

endmodule
