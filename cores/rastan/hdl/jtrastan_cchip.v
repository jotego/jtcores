/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

module jtrastan_cchip(
    input         rst,
    input         clk,
    input         cen,
    input         cchip_rstn,
    output        cchip_irqn,
    input         dip_pause,
    input         dip_test,
    input         cs,
    input  [10:0] addr,
    input  [ 7:0] din,
    output [ 7:0] dout,
    input         rnw,
    input         LVBL,
    input         rbisland,
    input         service,
    input  [ 1:0] cab_1p,
    input  [ 1:0] coin,
    input         tilt,
    input  [ 5:0] joystick1,
    input  [ 5:0] joystick2,
    output [11:0] cchip_mask_addr,
    input  [ 7:0] cchip_mask_data,
    output [12:0] cchip_eprom_addr,
    input  [ 7:0] cchip_eprom_data
);

wire       int1      = ~LVBL;
wire       cchip_rst = rst | ~cchip_rstn;
wire [7:0] pa_out;
reg        pa1_drv;
reg  [7:0] cc_pa, cc_pb, cc_pc, cc_an;

// TC0030CMD PA1 (~COMINT) is high-Z input after reset (spr_MA=8'hFF, spr_PAO=8'h00)
// and pulled high externally until firmware sets PAO[1]=1 and MA[1]=0.
always @(posedge clk) begin
    if( cchip_rst )
        pa1_drv <= 1'b0;
    else if( pa_out[1] )
        pa1_drv <= 1'b1;
end

assign cchip_irqn = pa1_drv ? pa_out[1] : 1'b1;

always @(posedge clk) begin
    cc_pa <= rbisland ? { service, cab_1p[0], cab_1p[1], 4'hf, 1'b0 } : 8'h00;
    cc_pb <= { 6'h3f, ~coin[1:0] };
    cc_pc <= rbisland ? { joystick1[5], joystick1[4], joystick1[0], joystick1[1],
                          joystick1[2], joystick1[3], dip_test, tilt } :
                        { 3'b111, cab_1p[0], tilt, service,
                          joystick1[5], joystick1[4] };
    cc_an <= rbisland ? { 1'b0, joystick2[5], joystick2[4], joystick2[0],
                          joystick2[1], joystick2[2], joystick2[3], 1'b1 } : 8'h00;
end

jttc0030cmd u_cchip(
    .rst        ( cchip_rst        ),
    .clk        ( clk              ),
    .cen        ( cen & dip_pause  ),
    .cs         ( cs               ),
    .addr       ( addr             ),
    .din        ( din              ),
    .dout       ( dout             ),
    .rnw        ( rnw              ),
    .dtack_n    (                  ),
    .int1       ( int1             ),
    .nmi_n      ( 1'b1             ),
    .pa_in      ( cc_pa            ),
    .pb_in      ( cc_pb            ),
    .pc_in      ( cc_pc            ),
    .pa_out     ( pa_out           ),
    .pb_out     (                  ),
    .pc_out     (                  ),
    .an         ( cc_an            ),
    .mrom_addr  ( cchip_mask_addr  ),
    .mrom_data  ( cchip_mask_data  ),
    .eprom_addr ( cchip_eprom_addr ),
    .eprom_data ( cchip_eprom_data ),
    .rom_addr   (                  ),
    .rom_cs     (                  ),
    // debug (unused)
    .dbg_pc     (                  ),
    .dbg_fetch  (                  )
);

endmodule
