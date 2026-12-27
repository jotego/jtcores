/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Sound board (sheets 6B, 7A, 7B, 9A, 9B, 10A). See doc/sound.md

module jtpole_sound(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,        // WSG scan: 1H, 4H-64H
    input             dip_pause,    // low stops the sound board and its MCUs
    input             clson,        // low clears the WSG gain and engine latches
    input             iosel,        // low resets the 52XX and 54XX
    // engine latches
    input      [ 5:0] xsound,
    input      [ 5:0] xson,
    // 06XX to 52XX/54XX
    input      [ 7:0] n06_dout,
    input      [ 1:0] n06_cs,       // bit 0 52XX, bit 1 54XX
    input      [ 1:0] n06_wr,
    // sound RAM, WSG scan port. The scan writes the phase accumulator back
    output     [ 9:0] scan_addr,
    output     [ 7:0] scan_dout,
    output            scan_we,
    input      [ 7:0] scan_din,
    // wave PROM 11D
    output     [ 7:0] wave_addr,
    input      [ 3:0] wave_data,
    // engine ROMs 12E/12F
    output     [13:0] eng_addr,
    output            eng_cs,
    input             eng_ok,
    input      [ 7:0] eng_data,
    // 52XX speech ROMs
    output     [14:0] pcm_addr,
    output            pcm_cs,
    input             pcm_ok,
    input      [ 7:0] pcm_data,
    // MCU programs
    output     [ 9:0] mcu52_addr,
    input      [ 7:0] mcu52_data,
    output     [ 9:0] mcu54_addr,
    input      [ 7:0] mcu54_data,
    // audio
    output signed [15:0] snd_l,
    output signed [15:0] snd_r,
    // debug
    input      [ 7:0] debug_bus,
    output     [ 7:0] st_dout
);

`ifndef NOSOUND
wire [ 3:0] gain1, gain2, gain3, gain4, sel, wave,
            snd52, snd54_0, snd54_1, snd54_2;
wire [ 7:0] eng_dac;
wire [ 2:0] eng_gain;
wire        eng_en, slot, adclk, snd52_we, snd54_owe, snd54_rwe;
wire signed [15:0] sound1, sound2, sound3, sound4,
                   node1, node2, node3, node4, engsnd,
                   chanl1, chanl2, chanl3, chanl4;
reg  signed [15:0] fold_l, fold_r;
wire               s48, snd_cen;

// SOUND1-4 folded to stereo: left SOUND1+3, right SOUND2+4 (doc/sound.md)
// Pause stops the whole sound board together with the Z80
assign snd_cen = pxl_cen & dip_pause;
assign s48     = snd_cen && hdump[6:0]==7'd0;
assign st_dout = debug_bus[0] ? { gain1, sel } : { 4'd0, wave };

function signed [15:0] sat16(input signed [16:0] a);
    sat16 = a[16]!=a[15] ? {a[16], {15{~a[16]}}} : a[15:0];
endfunction

always @(posedge clk) begin
    fold_l <= sat16( {sound1[15],sound1} + {sound3[15],sound3} );
    fold_r <= sat16( {sound2[15],sound2} + {sound4[15],sound4} );
end

jtframe_dcrm #(.SW(16),.SIGNED_INPUT(1)) u_dcrm_l(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( s48       ),
    .din    ( fold_l    ),
    .dout   ( snd_l     )
);

jtframe_dcrm #(.SW(16),.SIGNED_INPUT(1)) u_dcrm_r(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .sample ( s48       ),
    .din    ( fold_r    ),
    .dout   ( snd_r     )
);

jtpole_wsg u_wsg(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( snd_cen   ),
    .hdump      ( hdump     ),
    .clson      ( clson     ),
    .scan_addr  ( scan_addr ),
    .scan_dout  ( scan_dout ),
    .scan_we    ( scan_we   ),
    .scan_din   ( scan_din  ),
    .wave_addr  ( wave_addr ),
    .wave_data  ( wave_data ),
    .gain1      ( gain1     ),
    .gain2      ( gain2     ),
    .gain3      ( gain3     ),
    .gain4      ( gain4     ),
    .sel        ( sel       ),
    .wave       ( wave      ),
    .slot       ( slot      )
);

jtpole_eng u_eng(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( snd_cen   ),
    .hdump      ( hdump     ),
    .clson      ( clson     ),
    .xsound     ( xsound    ),
    .xson       ( xson      ),
    .eng_addr   ( eng_addr  ),
    .eng_cs     ( eng_cs    ),
    .eng_ok     ( eng_ok    ),
    .eng_data   ( eng_data  ),
    .dac        ( eng_dac   ),
    .gain       ( eng_gain  ),
    .en         ( eng_en    ),
    .adclk      ( adclk     )
);

jtpole_sndcus u_cus(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( snd_cen   ),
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

jtpole_snd_ana u_ana(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( snd_cen   ),
    .hdump      ( hdump     ),
    .gain1      ( gain1     ),
    .gain2      ( gain2     ),
    .gain3      ( gain3     ),
    .gain4      ( gain4     ),
    .sel        ( sel       ),
    .wave       ( wave      ),
    .snd52      ( snd52     ),
    .snd54_0    ( snd54_0   ),
    .snd54_1    ( snd54_1   ),
    .snd54_2    ( snd54_2   ),
    .eng_dac    ( eng_dac   ),
    .eng_gain   ( eng_gain  ),
    .eng_en     ( eng_en    ),
    .sound1     ( sound1    ),
    .sound2     ( sound2    ),
    .sound3     ( sound3    ),
    .sound4     ( sound4    ),
    .node1      ( node1     ),
    .node2      ( node2     ),
    .node3      ( node3     ),
    .node4      ( node4     ),
    .engsnd     ( engsnd    ),
    .chanl1     ( chanl1    ),
    .chanl2     ( chanl2    ),
    .chanl3     ( chanl3    ),
    .chanl4     ( chanl4    )
);
`else
// faster simulations (jtsim -nosnd): no WSG, engine, 52XX/54XX nor analogue
// model. The Z80 does not wait for the 52XX/54XX
assign { scan_addr, scan_dout, scan_we, wave_addr, eng_addr, eng_cs,
         pcm_addr, pcm_cs, mcu52_addr, mcu54_addr, snd_l, snd_r, st_dout } = 0;
/* verilator lint_off UNUSEDSIGNAL */
wire unused_snd = &{ rst, clk, pxl_cen, hdump, dip_pause, clson, iosel, xsound,
    xson, n06_dout, n06_cs, n06_wr, scan_din, wave_data, eng_ok, eng_data,
    pcm_ok, pcm_data, mcu52_data, mcu54_data, debug_bus };
/* verilator lint_on UNUSEDSIGNAL */
`endif

endmodule
