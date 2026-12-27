/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 15-1-2023 */

// Dial emulation using joystick, mouse or spinner

module jtframe_dial(
    input           rst,
    input           clk,
    input           lhbl,
    input           lvbl,
    // emulation based on mouse
    input           mouse_st,
    input     [8:0] mouse_dx,
    input     [8:0] mouse_dy,
    // emulation based on joysticks
    input     [9:0] joystick1, joystick2,
    input     [8:0] spinner_1, spinner_2,
    input     [1:0] sensty,
    // left analogue sticks, X axis (JTFRAME_DIAL_ANA)
    input     [7:0] ana_x1, ana_x2,
    input           raw,    // emulation via mouse may not work with raw enabled
    input           reverse,
    output    [1:0] dial_x,    dial_y
);

localparam B0 = `ifdef JTFRAME_DIALEMU_LEFT `JTFRAME_DIALEMU_LEFT `else 5 `endif,
           B1 = B0+1;

// JTFRAME_DIAL_NOJOY: the joystick buttons do not turn the dial. For cores
// that use every button for something else and read the joystick directly
localparam [0:0] JOYEMU = `ifdef JTFRAME_DIAL_NOJOY 1'b0 `else 1'b1 `endif;

// JTFRAME_DIAL_ANA: the X axis of the left analogue sticks turns the dial at
// a rate proportional to the stick beyond a dead zone, up to the joystick
// emulation rate that sensty selects. A centred stick leaves the dial alone.
// JTFRAME_DIAL_ANA_QUAD makes the rate grow with the square of the stick
// (same full-scale rate, finer near the centre) and implies JTFRAME_DIAL_ANA
localparam [0:0] ANAEN =
`ifdef JTFRAME_DIAL_ANA      1'b1 `elsif JTFRAME_DIAL_ANA_QUAD 1'b1 `else 1'b0 `endif;
localparam [0:0] ANAQUAD = `ifdef JTFRAME_DIAL_ANA_QUAD 1'b1 `else 1'b0 `endif;

localparam EMUSEN0 = `ifdef JTFRAME_DIAL_EMUSENS `JTFRAME_DIAL_EMUSENS
                     `else  8 `endif,
           EMUSEN1 = EMUSEN0 - (EMUSEN0>>2),
           EMUSEN2 = EMUSEN1 - (EMUSEN0>>2),
           EMUSEN3 = EMUSEN2 - (EMUSEN0>>2),
           SENSZ   = $clog2(EMUSEN0);

reg [SENSZ:0] line_cnt, act_line;
reg   [7:0] cnt1, cnt2;
reg         lhbl_l, lvbl_l, sel;
reg         i_1p, d_1p, inc_1p, inc_2p,
            i_2p, d_2p, dec_1p, dec_2p,
            up_1p, up_2p,
            last1,  last2, cen=0, up_joy;
wire        mouse_sel_x, mouse_sel_y;

wire        toggle1, toggle2, line, frame, aline,
            astep1, astep2, aright1, aright2, ainc1, ainc2;
reg   [1:0] mouse_sens;
wire        mouse_up_x, mouse_up_y;
wire        mouse_inc_x, mouse_dec_x;
wire        mouse_inc_y, mouse_dec_y;

assign toggle1  = last1 != spinner_1[8],
       toggle2  = last2 != spinner_2[8];
assign line     = lhbl & ~lhbl_l;
assign aline    = ~lhbl & lhbl_l;   // the stick steps at the other edge
// right is the decrement sequence, as a positive mouse dx
assign ainc1    = aright1 ^ ~reverse;
assign ainc2    = aright2 ^ ~reverse;
assign frame    = lvbl & ~lvbl_l;

always @* begin
    case( sensty ) // how often is the joystick check?
        1: { mouse_sens, act_line } = { 2'd3, EMUSEN0[SENSZ:0] }; // max pulses per frame
        0: { mouse_sens, act_line } = { 2'd2, EMUSEN1[SENSZ:0] };
        3: { mouse_sens, act_line } = { 2'd1, EMUSEN2[SENSZ:0] };
        2: { mouse_sens, act_line } = { 2'd0, EMUSEN3[SENSZ:0] }; // min pulses per frame
    endcase
    up_joy = |line_cnt & line;
    i_1p = sel ? JOYEMU & !joystick1[B0] : mouse_sel_x ? mouse_inc_x :  cnt1[7];
    d_1p = sel ? JOYEMU & !joystick1[B1] : mouse_sel_x ? mouse_dec_x : !cnt1[7];
    i_2p = sel ? JOYEMU & !joystick2[B0] : mouse_sel_y ? mouse_inc_y :  cnt2[7];
    d_2p = sel ? JOYEMU & !joystick2[B1] : mouse_sel_y ? mouse_dec_y : !cnt2[7];
	 inc_1p = reverse ? d_1p : i_1p;
	 dec_1p = reverse ? i_1p : d_1p;
	 inc_2p = reverse ? d_2p : i_2p;
	 dec_2p = reverse ? i_2p : d_2p;
end

jtframe_dial_mouse u_dial_mouse_x (
    .clk            ( clk          ),
    .spinner_strobe ( spinner_1[7] ),
    .line           ( line         ),
    .mouse_sens     ( mouse_sens   ),
    .mouse_st       ( mouse_st     ),
    .mouse_dx       ( mouse_dx     ),
    .mouse_inc      ( mouse_inc_x  ),
    .mouse_dec      ( mouse_dec_x  ),
    .mouse_up       ( mouse_up_x   ),
    .mouse_sel      ( mouse_sel_x  )
);

jtframe_dial_mouse u_dial_mouse_y (
    .clk            ( clk          ),
    .spinner_strobe ( spinner_2[7] ),
    .line           ( line         ),
    .mouse_sens     ( mouse_sens   ),
    .mouse_st       ( mouse_st     ),
    .mouse_dx       ( mouse_dy     ),
    .mouse_inc      ( mouse_inc_y  ),
    .mouse_dec      ( mouse_dec_y  ),
    .mouse_up       ( mouse_up_y   ),
    .mouse_sel      ( mouse_sel_y  )
);

// The dial update rythm is set to once every four lines
always @(posedge clk) begin
    lhbl_l    <= lhbl;
    lvbl_l    <= lvbl;
    cen       <= ~cen;

    if( line & |line_cnt )
                line_cnt <= line_cnt - 1'b1;
    if( frame ) line_cnt <= act_line;
    up_1p <= up_joy;
    up_2p <= up_joy;
    sel   <= up_joy;
    if( !up_joy && cen ) begin
        up_1p <= cnt1 != 0;
        up_2p <= cnt2 != 0;
        if( cnt1 != 0 ) cnt1 <= cnt1 + (cnt1[7] ? 8'd1 : 8'hff );
        if( cnt2 != 0 ) cnt2 <= cnt2 + (cnt2[7] ? 8'd1 : 8'hff );
    end
    if( toggle1 ) cnt1 <= { spinner_1[7],  {7{spinner_1[7]}} ^ {2'd0, 2'b10^sensty,3'd2} };
    if( toggle2 ) cnt2 <= { spinner_2[7],  {7{spinner_2[7]}} ^ {2'd0, 2'b10^sensty,3'd2} };
end

always @(posedge clk) begin
    last1 <= spinner_1[8];
    last2 <= spinner_2[8];
end

jtframe_dial_ana #(.SENSZ(SENSZ),.QUAD(ANAQUAD)) u_ana1(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .en         ( ANAEN         ),
    .frame      ( frame         ),
    .line       ( aline         ),
    .ana        ( ana_x1        ),
    .act        ( act_line      ),
    .step       ( astep1        ),
    .right      ( aright1       )
);

jtframe_dial_ana #(.SENSZ(SENSZ),.QUAD(ANAQUAD)) u_ana2(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .en         ( ANAEN         ),
    .frame      ( frame         ),
    .line       ( aline         ),
    .ana        ( ana_x2        ),
    .act        ( act_line      ),
    .step       ( astep2        ),
    .right      ( aright2       )
);

jt4701_dialemu u_dial1p(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pulse      ( astep1 | (raw ? toggle1 : mouse_up_x | up_1p) ),
    .inc        ( astep1 ?  ainc1 : raw ?  spinner_1[7] ^ reverse : inc_1p ),
    .dec        ( astep1 ? ~ainc1 : raw ? ~spinner_1[7] ^ reverse : dec_1p ),
    .dial       ( dial_x        )
);

jt4701_dialemu u_dial2p(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .pulse      ( astep2 | (raw ? toggle2 : mouse_up_y | up_2p) ),
    .inc        ( astep2 ?  ainc2 : raw ?  spinner_2[7] ^ reverse : inc_2p ),
    .dec        ( astep2 ? ~ainc2 : raw ? ~spinner_2[7] ^ reverse : dec_2p ),
    .dial       ( dial_y        )
);

endmodule

module jtframe_dial_mouse(
    input             clk,
    input             spinner_strobe,
    input             line,
    input       [1:0] mouse_sens,
    input             mouse_st,
    input       [8:0] mouse_dx,
    output reg        mouse_inc,
    output reg        mouse_dec,
    output            mouse_up,
    output reg        mouse_sel
);

reg        spinner_l;
reg [10:0] mouse_cnt;

always @(posedge clk) begin
    spinner_l <= spinner_strobe;

    // Automatically select spinner or mouse control
    if( mouse_st && mouse_cnt==0 ) begin
        mouse_sel <= 1;
        mouse_inc <=  mouse_dx[8];
        mouse_dec <= ~mouse_dx[8];
        mouse_cnt <=  { 2'd0, (mouse_dx[8] ? -mouse_dx : mouse_dx) } << mouse_sens;
    end else if( line ) begin
        if( mouse_cnt==0 ) begin
            mouse_inc <= 0;
            mouse_dec <= 0;
        end else begin
            mouse_cnt <= mouse_cnt - 1'd1;
        end
    end
    if( spinner_l != spinner_strobe ) mouse_sel <= 0;
end

assign mouse_up = mouse_sel & mouse_cnt!=0 && line;

endmodule

// Analogue stick to dial steps. Each frame adds the stick beyond the dead
// zone (m, 0-112) to an accumulator, weighted as m*112 (linear) or m*m
// (QUAD) and times act, the steps per frame at full scale. Each line gives
// one step while the accumulator holds a whole step (112*112), so fractions
// carry over to the next frame. A centred stick or a change of side drops the
// fraction
module jtframe_dial_ana #(parameter SENSZ=3, QUAD=0)(
    input              rst,
    input              clk,
    input              en,
    input              frame,
    input              line,
    input        [7:0] ana,     // 2's complement, right positive
    input    [SENSZ:0] act,
    output reg         step,
    output reg         right
);

localparam [ 7:0] DZ   = 8'd16;
localparam [ 7:0] FULL = 8'd128-DZ;
localparam [13:0] STEP = FULL*FULL;     // one dial step
localparam        AW   = SENSZ+16;

reg  [AW-1:0] acc;
reg           neg_l;
wire [   7:0] absv, mag, mul;
wire [  13:0] wgt;
wire [AW-1:0] add;

assign absv = ana[7] ? -ana : ana;      // -128 gives 128 (unsigned)
assign mag  = absv > DZ ? absv-DZ : 8'd0;
assign mul  = QUAD!=0 ? mag : FULL;
assign wgt  = { 6'd0, mag } * { 6'd0, mul };
assign add  = wgt * act;

always @(posedge clk) begin
    if( rst || !en ) begin
        acc   <= 0;
        neg_l <= 0;
        step  <= 0;
        right <= 0;
    end else begin
        step <= 0;
        if( frame ) begin
            neg_l <= ana[7];
            acc   <= mag==0 ? {AW{1'b0}} : neg_l!=ana[7] ? add : acc + add;
        end else if( line && acc >= { {AW-14{1'b0}}, STEP } ) begin
            acc   <= acc - { {AW-14{1'b0}}, STEP };
            step  <= 1;
            right <= !neg_l;
        end
    end
end

endmodule
