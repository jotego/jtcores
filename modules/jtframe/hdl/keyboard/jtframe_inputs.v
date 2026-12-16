/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-5-2021 */

module jtframe_inputs(
    input             rst,
    input             clk,
    input             vs,
    input             lvbl,
    input             lhbl,

    input             rot,
    input      [1:0]  rotate, joy1_pos,
    input             dial_raw_en,
    input             dial_reverse,
    input             dip_pause,
    input             lever_hold,   // JTFRAME_LEVER: 0 Toggle, 1 Hold
    input             gun_single,

    output            soft_rst,
    output            game_pause,

    input      [15:0] board_joy1, board_joy2, board_joy3, board_joy4, ana1, ana2,
    input             cab_active,
    input      [20:0] cab_inputs,
    input       [3:0] board_coin, board_start,

    input       [9:0] key_joy1, key_joy2, key_joy3, key_joy4,
    input       [3:0] key_start,   key_coin,
    input             key_service, key_test, key_tilt,
                      key_ctrl,    key_shift, key_plus, key_minus,
    input      [12:7] func_key,

    input             key_pause,
    input             osd_pause,
    input             key_reset,

    output      [9:0] game_joy1, game_joy2, game_joy3, game_joy4,
    output      [3:0] game_coin, game_start,
    output            game_service,
    output            game_test,
    output            game_tilt,
    output            locked, // disable joystick inputs

    // Mouse & Paddle
    input signed [8:0] bd_mouse_dx, bd_mouse_dy,
    input        [7:0] bd_mouse_f,
    input              bd_mouse_st,     // a pulse signals a mouse update
    input              bd_mouse_idx,

    input       [ 7:0] board_paddle_1, board_paddle_2,
    input       [ 1:0] sensty,
    input       [ 8:0] spinner_1,      spinner_2,

    output      [15:0] mouse_1p, mouse_2p,
    output      [ 1:0] mouse_strobe,
    output      [ 7:0] game_paddle_1, game_paddle_2,
    output      [ 1:0] dial_x, dial_y,

    // Lightguns
    output      [ 8:0] gun_1p_x, gun_1p_y, gun_2p_x, gun_2p_y,
                       cross1_x, cross1_y, cross2_x, cross2_y,
    output      [ 1:0] cross_disable,
    input              gun_crossh_en,

    input       [ 7:0] debug_bus,
    input              ioctl_lock,

    // input data recording
    input       [12:0] ioctl_addr,
    input       [ 7:0] ioctl_din,
    input       [ 7:0] ioctl_dout,
    input              ioctl_wr,
    output      [ 7:0] ioctl_merged,
    // debug
    output       [3:0] gfx_en,
    output       [5:0] snd_en,

    output             debug_toggle,
    output       [1:0] debug_plus,
    output       [1:0] debug_minus,
    // For simulation only
    input              ioctl_rom,
    input              joy_aux_en
);

parameter BUTTONS    = 2, WIDTH = 384, HEIGHT = 224;

wire [ 2:0] mouse_but_1p, mouse_but_2p;
wire [ 5:0] recjoy1;
wire [ 9:0] lock_joy1;
// joysticks before JTFRAME_LEVER, for the dial and mouse emulation
wire [ 9:0] raw_joy1, raw_joy2, raw_joy3, raw_joy4;
wire [ 9:0] lvr_joy1;
wire [ 3:0] sep_start;
wire [ 8:0] sep_gun1_x, sep_gun1_y, sep_cross1_x, sep_cross1_y;
wire [ 1:0] sep_cross_disable;

// This one passes unfiltered
assign  game_paddle_2 = board_paddle_2;

localparam START_BIT  = 6+(BUTTONS-2);
localparam COIN_BIT   = START_BIT+1;
localparam PAUSE_BIT  = COIN_BIT+1;
// JTFRAME_LEVER=n turns button n (joystick bit n+3) into a two-position lever
localparam LEVER_BIT  = `ifdef JTFRAME_LEVER `JTFRAME_LEVER+3 `else 4 `endif;

function [9:0] lever_joy(input [9:0] joy, input lever);
begin
    lever_joy = joy;
    lever_joy[LEVER_BIT] = lever;
end
endfunction

reg        joy_pause=0, joy_test=0, joy_service=0;
wire [3:0] joy_start, joy_coin;

`ifdef POCKET   // The Pocket only uses the small buttons at the front for these functions
    always @(posedge clk) begin
        joy_pause <= board_coin[0] & board_joy1[4];
        joy_test  <= board_coin[0] & board_joy1[5];
        joy_service <= 0;
    end
    assign joy_start = 0;
    assign joy_coin  = 0;
`else
    always @(posedge clk) begin
        if(cab_active) joy_pause <= 0;
        else
        joy_pause <= board_joy1[PAUSE_BIT] | board_joy2[PAUSE_BIT] | board_joy3[PAUSE_BIT] | board_joy4[PAUSE_BIT];
        joy_test <= joy_aux_en && !cab_active &&
            (board_joy1[BUTTONS+7] | board_joy2[BUTTONS+7] | board_joy3[BUTTONS+7] | board_joy4[BUTTONS+7]);
        joy_service <= joy_aux_en && !cab_active &&
            (board_joy1[BUTTONS+8] | board_joy2[BUTTONS+8] | board_joy3[BUTTONS+8] | board_joy4[BUTTONS+8]);
    end
    assign joy_start = { board_joy4[START_BIT], board_joy3[START_BIT], board_joy2[START_BIT], board_joy1[START_BIT]};
    assign joy_coin  = { board_joy4[COIN_BIT] , board_joy3[COIN_BIT] , board_joy2[COIN_BIT] , board_joy1[COIN_BIT]};
`endif

jtframe_joysticks u_joysticks(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .vs         ( vs            ),
    .rot        ( rot           ),
    .rot_ccw    ( rotate[1]     ),
    .locked     ( locked        ),
    .joy1_pos   ( joy1_pos      ),

    .board_coin ( board_coin    ),
    .board_start( board_start   ),
    .key_coin   ( key_coin      ),
    .key_start  ( key_start     ),
    .key_service( key_service   ),
    .joy_service( joy_service   ),
    .cab_active ( cab_active    ),
    .cab_inputs ( cab_inputs    ),
    .key_reset  ( key_reset     ),
    .joy_coin   ( joy_coin      ),
    .joy_start  ( joy_start     ),

    .ana1       ( ana1          ),
    .ana2       ( ana2          ),
    .board_joy1 ( board_joy1    ),
    .board_joy2 ( board_joy2    ),
    .board_joy3 ( board_joy3    ),
    .board_joy4 ( board_joy4    ),
    .key_joy1   ( key_joy1      ),
    .key_joy2   ( key_joy2      ),
    .key_joy3   ( key_joy3      ),
    .key_joy4   ( key_joy4      ),
    .joy_test   ( joy_test      ),
    .key_test   ( key_test      ),
    .key_tilt   ( key_tilt      ),

    .mouse_but_1p( mouse_but_1p ),
    .mouse_but_2p( mouse_but_2p ),

    .recjoy1    ( recjoy1       ),
    .lock_joy1  ( lock_joy1     ),
    .game_joy1  ( raw_joy1      ),
    .game_joy2  ( raw_joy2      ),
    .game_joy3  ( raw_joy3      ),
    .game_joy4  ( raw_joy4      ),

    .game_coin  ( game_coin     ),
    .game_start ( sep_start     ),
    .game_test  ( game_test     ),
    .game_tilt  ( game_tilt     ),
    .game_service(game_service  ),
    .soft_rst   ( soft_rst      )
);

`ifdef JTFRAME_LEVER
    wire [3:0] lever_btn, lever_n;

    assign lever_btn = { raw_joy4[LEVER_BIT], raw_joy3[LEVER_BIT],
                         raw_joy2[LEVER_BIT], raw_joy1[LEVER_BIT] };
    assign lvr_joy1  = lever_joy( raw_joy1, lever_n[0] );
    assign game_joy2 = lever_joy( raw_joy2, lever_n[1] );
    assign game_joy3 = lever_joy( raw_joy3, lever_n[2] );
    assign game_joy4 = lever_joy( raw_joy4, lever_n[3] );

    jtframe_lever u_lever(
        .rst        ( rst           ),
        .clk        ( clk           ),
        .vs         ( vs            ),
        .hold       ( lever_hold    ),
        .btn_n      ( lever_btn     ),
        .lever_n    ( lever_n       )
    );
`else
    assign lvr_joy1  = raw_joy1;
    assign game_joy2 = raw_joy2;
    assign game_joy3 = raw_joy3;
    assign game_joy4 = raw_joy4;
`endif

jtframe_debug_keys u_debugkeys(
    .rst        ( rst           ),
    .clk        ( clk           ),

    .ctrl       ( key_ctrl      ),
    .shift      ( key_shift     ),
    .func_key   ( func_key      ),
    .coin_n     ( game_coin[0]  ),
    .start_n    ( game_start[0] ),
    .joy_n      ( lock_joy1     ),
    .plus       ( key_plus      ),
    .minus      ( key_minus     ),

    .gfx_en     ( gfx_en        ),
    .snd_en     ( snd_en        ),

    .debug_toggle( debug_toggle ),
    .debug_plus ( debug_plus    ),
    .debug_minus( debug_minus   )
);

wire pause_key, pause_osd, advance_key;
assign pause_key = key_pause && !cab_active;
assign pause_osd = osd_pause && !cab_active;
assign advance_key = (key_service | joy_service) && !cab_active;

jtframe_pause u_pause(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .key_pause  ( pause_key     ),
    .joy_pause  ( joy_pause     ),
    .osd_pause  ( pause_osd     ),
    .adv_frame  ( advance_key   ),
    .lvbl       ( lvbl          ),
    .game_pause ( game_pause    )
);

// Dial emulation
jtframe_dial u_dial(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .lhbl       ( lhbl          ),
    .lvbl       ( lvbl          ),

    // with spinner
    .spinner_1  ( spinner_1     ),
    .spinner_2  ( spinner_2     ),
    .sensty     ( sensty        ),
    .ana_x1     ( ana1[7:0]     ),
    .ana_x2     ( ana2[7:0]     ),
    .raw        ( dial_raw_en   ),
    .reverse    ( dial_reverse  ),

    // with joystick or mouse
    .joystick1  ( raw_joy1      ),
    .joystick2  ( raw_joy2      ),
    .mouse_st   ( bd_mouse_st    ),
    .mouse_dx   ( bd_mouse_dx   ),
    .mouse_dy   ( bd_mouse_dy   ),

    .dial_x     ( dial_x        ),
    .dial_y     ( dial_y        )
);

// Paddle emulation using the mouse
jtframe_paddle u_paddle(
    .rst        ( rst            ),
    .clk        ( clk            ),
    .hw_paddle  ( board_paddle_1 ),
    .mouse_dx   ( bd_mouse_dx    ),
    .mouse_st   ( bd_mouse_st    ),
    .paddle     ( game_paddle_1  )
);

jtframe_mouse u_mouse(
    .rst        ( rst          ),
    .clk        ( clk          ),
    .lock       ( locked       ),

    // Mouse emulation
    .joyn1      ( raw_joy1[3:0]),
    .joyn2      ( raw_joy2[3:0]),

    // Actual mouse input
    .mouse_dx   ( bd_mouse_dx  ),
    .mouse_dy   ( bd_mouse_dy  ),
    .mouse_f    ( bd_mouse_f   ),
    .mouse_st   ( bd_mouse_st  ),
    .mouse_idx  ( bd_mouse_idx ),
    .mouse_1p   ( mouse_1p     ),
    .mouse_2p   ( mouse_2p     ),
    .mouse_strobe(mouse_strobe ),
    .but_1p     ( mouse_but_1p ),
    .but_2p     ( mouse_but_2p )
);

jtframe_lightgun #(.WIDTH(WIDTH), .HEIGHT(HEIGHT)
) u_lightgun(
    .rst          ( rst           ),
    .clk          ( clk           ),
    .vs           ( vs            ),
    .debug_bus    ( debug_bus     ),
    .gun_crossh_en( gun_crossh_en ),
    .rotate       ( rotate        ),
    .sensty       ( sensty        ),
    .cross_disable( sep_cross_disable ),
    .game_joy1    ( board_joy1[3:0] | key_joy1[3:0]  ),
    .game_joy2    ( board_joy2[3:0] | key_joy2[3:0]  ),
    .mouse_1p     ( mouse_1p      ),
    .mouse_2p     ( mouse_2p      ),
    .joyana1      ( ana1          ),
    .joyana2      ( ana2          ),
    .mouse_strobe ( mouse_strobe  ),
    .gun_1p_x     ( sep_gun1_x    ),
    .gun_1p_y     ( sep_gun1_y    ),
    .gun_2p_x     ( gun_2p_x      ),
    .gun_2p_y     ( gun_2p_y      ),
    .cross1_x     ( sep_cross1_x  ),
    .cross1_y     ( sep_cross1_y  ),
    .cross2_x     ( cross2_x      ),
    .cross2_y     ( cross2_y      )
);

jtframe_lightgun_single #(.BUTTONS(BUTTONS)) u_gun_single(
    .rst              ( rst               ),
    .clk              ( clk               ),
    .en               ( gun_single        ),
    .raw1_in          ( raw_joy1          ),
    .raw2_in          ( raw_joy2          ),
    .joy1_in          ( lvr_joy1          ),
    .joy2_in          ( game_joy2         ),
    .start_in         ( sep_start         ),
    .gun1_x_in        ( sep_gun1_x        ),
    .gun1_y_in        ( sep_gun1_y        ),
    .gun2_x_in        ( gun_2p_x          ),
    .gun2_y_in        ( gun_2p_y          ),
    .cross1_x_in      ( sep_cross1_x      ),
    .cross1_y_in      ( sep_cross1_y      ),
    .cross2_x_in      ( cross2_x          ),
    .cross2_y_in      ( cross2_y          ),
    .cross_disable_in ( sep_cross_disable ),
    .joy1             ( game_joy1         ),
    .start            ( game_start        ),
    .gun1_x           ( gun_1p_x          ),
    .gun1_y           ( gun_1p_y          ),
    .cross1_x         ( cross1_x          ),
    .cross1_y         ( cross1_y          ),
    .cross_disable    ( cross_disable     )
);

jtframe_beta_lock u_lock(
    .clk        ( clk           ),
    .ioctl_lock ( ioctl_lock    ),
    .ioctl_addr (ioctl_addr[1:0]),
    .ioctl_dout ( ioctl_dout    ),
    .ioctl_wr   ( ioctl_wr      ),
    .locked     ( locked        )
);

// Record user inputs
localparam RECAW=`ifdef JTFRAME_INPUT_RECORD_AW `JTFRAME_INPUT_RECORD_AW `else 8 `endif;

jtframe_rec_inputs #(
    .RECAW     ( RECAW      )
) u_rec(
    .rst            ( rst           ),
    .clk            ( clk           ),

    .vs             ( vs            ),
    .dip_pause      ( dip_pause     ),

    .game_start     ( game_start    ),
    .game_coin      ( game_coin     ),
    .joystick       ( recjoy1       ),

    .ioctl_addr     ( ioctl_addr    ),
    .ioctl_din      ( ioctl_din     ),
    .ioctl_merged   ( ioctl_merged  )
);

endmodule
