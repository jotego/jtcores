/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Steering converter. The wheel's optical coupler (sheets 2A, 3A) gives two
// lines, ST1 and ST2, that reach the 53XX through 4584 inverters (sheet 8B):
// ST2 on R0 (clock) and ST1 on R4 (direction). The 53XX program (mode 0,
// 53xx.bin 0A2-0F8) adds one to its count on each rising edge of R0 while R4
// is high and subtracts one while R4 is low.
//
// Each steering unit is one pulse of the clock line: R4 and the rising edge
// of R0 change on the same clock (the 53XX reads R0 at 0A4 and R4 at 0AA, so
// it sees both), and R0 falls PERIOD clk cycles later. The next unit starts
// PERIOD cycles after that. A reversal never cuts a pulse short: the pulse
// in progress ends first. The 53XX polls R0 about every 240 us (60 machine
// cycles) in its main loop, but the 06XX interrupts that serve the Z80 reads
// stretch the loop: with 500 us levels the replay bench loses units, with
// 1 ms none (up to 8 units per frame).
//
// Sources, added together, as the wheel of the cabinet:
//   left, right  digital buttons (D-pad), active low. One unit every
//                DPAD_PERIOD clk cycles while held (4 units per frame by
//                default, like MAME's PORT_KEYDELTA(4) for the dial)
//   dial_x       quadrature from jtframe_dial (mouse or spinner; the
//                joystick does not drive it: JTFRAME_DIAL_NOJOY). One unit
//                per quadrature step.
//                jtframe's increment sequence (00-01-11-10) is a negative
//                mouse dx (left), so it counts as steering left
// The analogue stick does not drive the 53XX: with the stick steering DIP
// switch, sub1 takes the car heading from jtpole_stick instead.
//
// No unit starts or ends while the 53XX is stopped (run low, as during a
// pause), and the pending units are dropped while it is in reset (clr).
//
// Right is a positive unit: it raises the 53XX count, as MAME's dial does
// when it increments.

module jtpole_steer #(parameter
    PERIOD      = 49152,    // clk cycles per level of the clock line (1 ms at 49.152 MHz)
    DPAD_PERIOD = 202752,   // clk cycles per unit while a button is held (4 units/frame)
    MAXPEND     = 8         // pending units kept at most, per direction
)(
    input             rst,
    input             clk,
    input             clr,      // the 53XX is in reset
    input             run,      // the 53XX runs (low while paused)
    input             left,     // active low
    input             right,    // active low
    input      [ 1:0] dial_x,
    output reg        st_clk,   // R0 of the 53XX (after the inverter)
    output reg        st_dir    // R4 of the 53XX: 1 right, 0 left
);

localparam PW = $clog2(PERIOD);
localparam DW = $clog2(DPAD_PERIOD);
localparam signed [5:0] MAXP = MAXPEND;

reg  [  1:0] dial_l;
reg  signed [5:0] pend, nx_pend;    // units still to send, positive is right
reg  [PW-1:0] tcnt;
reg  [DW-1:0] dcnt;
reg           step_l, step_r, dtick, add_r, add_l;
wire          tick;

assign tick   = tcnt==0;

always @* begin
    // quadrature decoder
    step_l = 0;
    step_r = 0;
    case( { dial_l, dial_x } )
        4'b00_01, 4'b01_11, 4'b11_10, 4'b10_00: step_l = 1;
        4'b00_10, 4'b10_11, 4'b11_01, 4'b01_00: step_r = 1;
        default:;
    endcase
    dtick   = dcnt==0;
    add_r   = step_r || (dtick && !right && left);
    add_l   = step_l || (dtick && !left && right);
    nx_pend = pend;
    if( add_r && pend <  MAXP ) nx_pend = nx_pend + 6'sd1;
    if( add_l && pend > -MAXP ) nx_pend = nx_pend - 6'sd1;
end

always @(posedge clk) begin
    if( rst ) begin
        dial_l <= 0;
        pend   <= 0;
        tcnt   <= 0;
        dcnt   <= 0;
        st_clk <= 0;
        st_dir <= 0;
    end else begin
        dial_l <= dial_x;
        if( clr ) begin
            // the first unit after the 53XX reset waits a whole period
            pend   <= 0;
            st_clk <= 0;
            tcnt   <= PERIOD[PW-1:0]-1'd1;
        end else if( run ) begin
            pend   <= nx_pend;
            tcnt   <= tick ? PERIOD[PW-1:0]-1'd1 : tcnt-1'd1;
            // the button timer waits at 0 while no button is held, so a press
            // gives its first unit at once
            if( left && right )
                dcnt <= 0;
            else
                dcnt <= dtick ? DPAD_PERIOD[DW-1:0]-1'd1 : dcnt-1'd1;
            if( tick ) begin
                if( st_clk ) begin
                    st_clk <= 0;            // end of the pulse in progress
                end else if( nx_pend > 0 ) begin
                    st_dir <= 1;
                    st_clk <= 1;
                    pend   <= nx_pend - 6'sd1;
                end else if( nx_pend < 0 ) begin
                    st_dir <= 0;
                    st_clk <= 1;
                    pend   <= nx_pend + 6'sd1;
                end
            end
        end
    end
end

endmodule
