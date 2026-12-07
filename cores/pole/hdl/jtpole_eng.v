/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Engine sound, digital part (sheet 9B). See doc/sound.md

module jtpole_eng(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,
    input             clson,
    input      [ 5:0] xsound,
    input      [ 5:0] xson,
    // engine ROMs 12E/12F
    output     [13:0] eng_addr,
    output            eng_cs,
    input             eng_ok,
    input      [ 7:0] eng_data,
    // to the analogue part
    output reg [ 7:0] dac,          // R-2R DAC input
    output     [ 2:0] gain,         // XSON[5:3]: 4066 switches over R166-R168
    output            en,           // XSOUND bit 0: 4066 11M on ENGSND
    output reg        adclk         // one clk strobe per ADCLK pulse, for tests
);

wire [5:0] lsb, msb;
wire       cen16, z_hi, eno_hi, y;
reg [10:0] cnt;
reg [13:0] addr_l;
reg        fresh;

assign lsb      = clson ? xsound : 6'd0;
assign msb      = clson ? xson   : 6'd0;
assign cen16    = pxl_cen && hdump[4:0]==5'h1f;   // 16H rising edge
assign eng_addr = { ~msb[5], msb[4:3], cnt };
assign eng_cs   = 1;
assign gain     = msb[5:3];
assign en       = lsb[0];

// 11C, most significant stage
jt7497 u_hi(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .cen    ( cen16     ),
    .clr    ( 1'b0      ),
    .en_n   ( 1'b0      ),
    .strb_n ( 1'b0      ),
    .unity  ( 1'b1      ),
    .rate   ( msb       ),
    .z_n    ( z_hi      ),
    .y      (           ),
    .en_o_n ( eno_hi    ),
    .cnt    (           )
);

// 12B, least significant stage
jt7497 u_lo(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .cen    ( cen16     ),
    .clr    ( 1'b0      ),
    .en_n   ( eno_hi    ),
    .strb_n ( eno_hi    ),
    .unity  ( z_hi      ),
    .rate   ( {lsb[5:1], 1'b0} ),
    .z_n    (           ),
    .y      ( y         ),
    .en_o_n (           ),
    .cnt    (           )
);

// The pulse of a 16H period is y during that period. The counter advances
// once per pulse
always @(posedge clk) begin
    if( rst ) begin
        cnt   <= 0;
        adclk <= 0;
    end else begin
        adclk <= cen16 && y;
        if( cen16 && y ) cnt <= cnt + 11'd1;
    end
end

always @(posedge clk) addr_l <= eng_addr;

// accept the ROM data once the address has been stable for a clock
always @(posedge clk) begin
    if( rst ) begin
        dac   <= 8'h80;
        fresh <= 0;
    end else begin
        if( addr_l != eng_addr ) fresh <= 0;
        else if( eng_ok ) begin
            dac   <= eng_data;
            fresh <= 1;
        end
    end
end

`ifdef SIMULATION
integer late = 0;
always @(posedge clk) begin
    if( pxl_cen && hdump[4:0]==5'd16 && !fresh && !rst ) begin
        late = late + 1;
        if( late < 4 ) $display("jtpole_eng: the engine ROM byte was late at the DAC sample (%0t)", $time);
    end
end
final if( late!=0 ) $display("jtpole_eng: %0d late engine ROM bytes in total", late);
`endif

endmodule
