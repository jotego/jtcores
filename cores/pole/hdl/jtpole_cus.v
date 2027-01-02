/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Z80-side customs and inputs (sheets 8A, 8B). See doc/cpu.md

module jtpole_cus #(parameter
    STEER_PERIOD = 49152,   // clk cycles per level of the steering clock line (1 ms)
    STEER_DPAD   = 202752   // clk cycles per steering unit while a D-pad button is held
)(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,        // hdump[0] = 1H
    input             lvbl,         // /VBLANK (low while blanking): 51XX /TC
    input             dip_pause,    // low stops the 06XX, the MCUs and the ADC
    // LS259 8E
    input             iosel,        // low resets the 51/52/53/54
    input             gasel,        // ADC input: 1 gas, 0 brake
    input             sb0,          // 51XX start line
    // Z80: 06XX
    input             cpu_a8,       // 1 control (9100), 0 data (9000)
    input             n06_we,       // one-clk strobe on Z80 writes to 9000-9FFF
    input      [ 7:0] cpu_dout,
    output     [ 7:0] n06_din,      // read data for 9000-9FFF
    output            nmi_n,
    // Z80: ADC0804 at I/O 00
    input             adc_we,       // one-clk strobe, OUT (00)
    input             adc_rd,       // one-clk strobe, IN (00)
    output     [ 7:0] adc_dout,
    output            adc_intr_n,   // READY bit 3
    // cabinet
    input      [ 6:0] joystick1,    // active low. 0 right, 1 left, 4 gas, 5 brake, 6 gear (JTFRAME_LEVER)
    input      [ 3:0] coin,         // active low
    input             service,      // active low
    input             dip_test,     // active low
    input      [ 1:0] dial_x,
    input      [15:0] triggers,
    input      [15:0] joyana_r1,    // Y: up gas, down brake
    input      [23:0] dipsw,        // DSWA 7-0, DSWB 15-8, bit 23 service mode (active low). Bits 22-21 go to the video and sub1
    output     [ 1:0] coin_cnt,     // coin counters: bit 0 CC1 (coin 1), bit 1 CC2. High while counting
    // 06XX to the 52XX (bit 0) and 54XX (bit 1)
    output     [ 7:0] n06_dout,
    output     [ 1:0] n06_cs,       // high while the chip is selected (MCU IRQ)
    output     [ 1:0] n06_wr,       // write strobes
    // MCU programs
    output     [ 9:0] mcu51_addr,
    input      [ 7:0] mcu51_data,
    output     [ 9:0] mcu53_addr,
    input      [ 7:0] mcu53_data,
    // debug
    input      [ 7:0] debug_bus,
    output reg [ 7:0] st_dout
);

wire [15:0] rin51, rin53;
wire [ 7:0] dout51, dout53, gas, brake, adc_vin, ana_up, ana_down;
wire [ 3:0] io_n, wr, pout51;
wire        cus_cen, mcu_cen, cen64, cen_adc, rw, st_clk, st_dir, gear_n, tc_n;
reg         mcu_rst;

assign mcu_cen  = cus_cen && hdump[1:0]==2'b00;
assign cen64    = cus_cen && hdump[6:0]==7'h7f;
assign cen_adc  = cus_cen && hdump[3:0]==4'hf;
assign cus_cen  = pxl_cen & dip_pause;
assign tc_n     = lvbl;     // /TC is /VBLANK (sheets 8B, 7A): falls when the blanking starts
assign n06_cs   = ~io_n[3:2];
assign n06_wr   = wr[3:2];
assign coin_cnt = { ~pout51[2], ~pout51[3] }; // P3 (pin 12) drives CC1, P2 (pin 11) CC2
assign gear_n   = joystick1[6]; // JTFRAME_LEVER level, high at rest
assign adc_vin  = gasel ? gas : brake;
assign ana_up   = joyana_r1[15] ? -joyana_r1[15:8] : 8'd0;
assign ana_down = joyana_r1[15] ? 8'd0 : joyana_r1[15:8];
// IN0 on R8-R15 (MAME IN0), start SB1 looped back from SB0 (doc/cpu.md)
assign rin51    = { dip_test & dipsw[23], service, coin[1:0], 1'b1, sb0, gear_n, 1'b1, dipsw[15:8] };
assign rin53    = { dipsw[7:0], 3'd0, st_dir, 3'd0, st_clk };

always @(posedge clk) mcu_rst <= rst | ~iosel;

always @(posedge clk) begin
    case( debug_bus[1:0] )
        0: st_dout <= { 2'd0, rw, nmi_n, io_n };
        1: st_dout <= dout51;
        2: st_dout <= dout53;
        3: st_dout <= adc_dout;
    endcase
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
    .rw         ( rw        ),
    .wr_data    ( n06_dout  ),
    .wr         ( wr        ),
    .rd0        ( dout51    ),
    .rd1        ( dout53    ),
    .rd2        ( 8'hff     ),
    .rd3        ( 8'hff     )
);

jtcus51 u_51(
    .rst        ( mcu_rst   ),
    .clk        ( clk       ),
    .cen        ( mcu_cen   ),
    .rom_addr   ( mcu51_addr),
    .rom_data   ( mcu51_data),
    .irq_n      ( io_n[0]   ),
    .rw         ( rw        ),
    .wr         ( wr[0]     ),
    .din        ( n06_dout  ),
    .dout       ( dout51    ),
    .rin        ( rin51     ),
    .tc_n       ( tc_n      ),
    .pout       ( pout51    )
);

jtcus53 u_53(
    .rst        ( mcu_rst   ),
    .clk        ( clk       ),
    .cen        ( mcu_cen   ),
    .rom_addr   ( mcu53_addr),
    .rom_data   ( mcu53_data),
    .irq_n      ( io_n[1]   ),
    .dout       ( dout53    ),
    .kin        ( 4'd0      ),
    .rin        ( rin53     ),
    .pout       (           )
);

jtpole_steer #(.PERIOD(STEER_PERIOD),.DPAD_PERIOD(STEER_DPAD)) u_steer(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .clr        ( mcu_rst   ),
    .run        ( dip_pause ),
    .left       ( joystick1[1] ),
    .right      ( joystick1[0] ),
    .dial_x     ( dial_x    ),
    .st_clk     ( st_clk    ),
    .st_dir     ( st_dir    )
);

jtpole_pedal u_gas(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .lvbl       ( lvbl      ),
    .button     ( joystick1[4] ),
    .trigger    ( triggers[15:8] ),
    .ana        ( ana_up    ),
    .value      ( gas       )
);

jtpole_pedal u_brake(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .lvbl       ( lvbl      ),
    .button     ( joystick1[5] ),
    .trigger    ( triggers[7:0] ),
    .ana        ( ana_down  ),
    .value      ( brake     )
);

jtpole_adc u_adc(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen_adc   ),
    .we         ( adc_we    ),
    .rd         ( adc_rd    ),
    .vin        ( adc_vin   ),
    .dout       ( adc_dout  ),
    .intr_n     ( adc_intr_n)
);

endmodule
