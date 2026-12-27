/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 8-12-2026 */

// 8751 MCU of Choplifter and Shooting Master (IC74, Shooting Master sheet 3)
// P1.0     Z80 /INT
// P1.4-3   MOVX space: 0 Z80 memory, 1 banked ROM, 2 Z80 I/O, 3 none
// P1.6     Z80 BUSREQ
// INT0     /INT from PAL IC11 pin 15 (line DF)
// INT1     /PINT, 8255 PB6
// T0       Z80 interrupt acknowledge
// The program ROM is a PROM BRAM in mem.yaml. The bus logic (PLS153 IC50
// and its LS161 sequencer) is replaced by a handshake: the MCU stops while
// its MOVX access is outstanding (x_acc high and x_done low)
module jtsys1_mcu(
    input             rst,
    input             clk,
    input             cen,       // 8 MHz
    input             int0n,
    input             int1n,
    input             intack,    // Z80 interrupt acknowledge

    // program ROM
    output reg [11:0] rom_addr,
    input       [7:0] rom_data,

    output            busrq,
    output            z80_int_n,
    output      [1:0] mode,

    // external memory (MOVX)
    output reg [15:0] x_addr,
    output reg  [7:0] x_dout,
    output reg        x_wr,
    output reg        x_acc,
    input       [7:0] x_din,
    input             x_done
);

wire [15:0] pre_addr, pre_rom;
wire [ 7:0] pre_dout, p1_o, ram_din, ram_q;
wire [ 6:0] ram_addr;
wire        pre_wr, pre_acc, ram_we, cen_g, t0;
reg  [ 7:0] rom_l;
reg  [ 3:0] t0_cnt;
reg         intack_l;

assign cen_g     = cen & ~(x_acc & ~x_done);
assign busrq     = p1_o[6];
assign z80_int_n = p1_o[0];
assign mode      = p1_o[4:3];
assign t0        = t0_cnt==0;

always @(posedge clk) begin
    x_addr   <= pre_addr;
    x_dout   <= pre_dout;
    x_wr     <= pre_wr;
    x_acc    <= pre_acc;
    rom_addr <= pre_rom[11:0];
    if( cen_g ) rom_l <= rom_data; // same latency as the BRAM read in jtframe_8751mcu
end

// The acknowledge cycle is shorter than a machine cycle. T0 is kept low for
// 15 oscillator periods so the timer samples it at least once
always @(posedge clk) begin
    if( rst ) begin
        t0_cnt   <= 0;
        intack_l <= 0;
    end else begin
        intack_l <= intack;
        if( intack && !intack_l )
            t0_cnt <= 4'hf;
        else if( cen_g && t0_cnt!=0 )
            t0_cnt <= t0_cnt - 4'd1;
    end
end

// jt8051/syn/timing.sdc needs this instance to be called u_ramu
jtframe_ram_rst #(.AW(7),.CEN_RD(1)) u_ramu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen_g     ),
    .addr       ( ram_addr  ),
    .data       ( ram_din   ),
    .we         ( ram_we    ),
    .q          ( ram_q     )
);

jt8051 u_mcu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen_g     ),
    .int0n      ( int0n     ),
    .int1n      ( int1n     ),
    .p0_i       ( 8'hff     ),
    .p1_i       ( p1_o      ),
    .p2_i       ( 8'hff     ),
    .p3_i       ( { 3'b111, t0, int1n, int0n, 2'b11 } ),
    .p0_o       (           ),
    .p1_o       ( p1_o      ),
    .p2_o       (           ),
    .p3_o       (           ),
    .rom_data   ( rom_l     ),
    .rom_addr   ( pre_rom   ),
    .ram_din    ( ram_q     ),
    .ram_dout   ( ram_din   ),
    .ram_addr   ( ram_addr  ),
    .ram_we     ( ram_we    ),
    .x_din      ( x_din     ),
    .x_dout     ( pre_dout  ),
    .x_addr     ( pre_addr  ),
    .x_wr       ( pre_wr    ),
    .x_acc      ( pre_acc   )
);

endmodule
