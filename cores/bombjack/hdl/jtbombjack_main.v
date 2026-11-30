/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_main(
    input              rst,
    input              clk,
    input              cen_4,
    input              lvbl,
    input       [ 8:0] hdump,
    input              dip_pause,

    input       [ 1:0] cab_1p,
    input       [ 1:0] coin,
    input       [ 4:0] joystick1,
    input       [ 4:0] joystick2,
    input       [15:0] dipsw,

    output      [15:0] main_addr,
    output      [ 7:0] cpu_dout,
    output reg         rom_cs,
    input       [ 7:0] rom_data,
    input              rom_ok,

    output             ram_we,
    input       [ 7:0] ram_dout,
    output      [ 1:0] vram_we,
    input       [15:0] vram_dout,
    output      [ 3:0] oram_we,
    input       [31:0] oram_dout,
    output      [ 1:0] pal_we,
    input       [15:0] pal_dout,

    output      [ 3:0] objlo,
    output      [ 3:0] objhi,
    output      [ 4:0] bgsel,
    output             flip,
    output             latch_we,

    input       [ 1:0] ioctl_addr,
    output      [ 7:0] ioctl_din
);
`ifndef NOMAIN
wire        mreq_n, rfsh_n, wr_n, nmi_n, mewr, nmi_edge, sw, hbl, bus_cen;
reg  [ 7:0] cpu_din, oram8, cab_dout;
reg  [ 1:0] vreg_addr;
reg         nmion, ram_cs, vram_cs, oram_cs, sctrl_cs, pal_cs, bg_cs,
            io_cs, snd_cs, vreg_cs, wait_n;

assign mewr     = !mreq_n && rfsh_n && !wr_n;
assign ram_we   = ram_cs  & mewr;
assign vram_we  = {2{vram_cs & mewr}} & {  main_addr[10], ~main_addr[10] };
assign oram_we  = {4{oram_cs & mewr}} & { main_addr[1:0]==3, main_addr[1:0]==2,
                                          main_addr[1:0]==1, main_addr[1:0]==0 };
assign pal_we   = {2{pal_cs  & mewr}} & {  main_addr[0], ~main_addr[0] };
assign latch_we = snd_cs & mewr;
assign nmi_edge = ~lvbl & dip_pause;
assign sw       = hdump[2] & ~hdump[1];
assign hbl      = ~hdump[8] & ~&hdump[6:3];
assign bus_cen  = cen_4 & wait_n;

always @* begin
    rom_cs   = 0;
    ram_cs   = 0;
    vram_cs  = 0;
    oram_cs  = 0;
    sctrl_cs = 0;
    pal_cs   = 0;
    bg_cs    = 0;
    io_cs    = 0;
    snd_cs   = 0;
    if( !mreq_n && rfsh_n ) case( main_addr[15:14] )
        0,1,3: rom_cs = 1;
        2: case( main_addr[13:11] )
            0,1: ram_cs  = 1;
            2:   vram_cs = 1;
            3: case( main_addr[10:9] )
                0: oram_cs  = 1;
                1: sctrl_cs = 1;
                2: pal_cs   = 1;
                3: bg_cs    = 1;
            endcase
            6:   io_cs  = 1;
            7:   snd_cs = 1;
            default:;
        endcase
    endcase
    vreg_cs   = mewr && (sctrl_cs || bg_cs || (io_cs && main_addr[2:1]==2));
    vreg_addr = sctrl_cs ? { 1'b0, main_addr[0] } : bg_cs ? 2'd2 : 2'd3;
end

always @* begin
    case( main_addr[1:0] )
        0: oram8 = oram_dout[ 7: 0];
        1: oram8 = oram_dout[15: 8];
        2: oram8 = oram_dout[23:16];
        3: oram8 = oram_dout[31:24];
    endcase
    cpu_din = rom_cs  ? rom_data :
              ram_cs  ? ram_dout :
              vram_cs ? (main_addr[10] ? vram_dout[15:8] : vram_dout[7:0]) :
              oram_cs ? oram8 :
              pal_cs  ? (main_addr[0]  ? pal_dout[15:8]  : pal_dout[7:0] ) :
              io_cs   ? cab_dout : 8'hff;
end

always @(posedge clk) begin
    if( rst ) begin
        wait_n <= 1;
    end else if( cen_4 ) begin
        wait_n <= ~(vram_cs & ~sw & ~hbl);
    end
end

always @(posedge clk) begin
    case( main_addr[2:0] )
        0: cab_dout <= { 3'd0, ~joystick1 };
        1: cab_dout <= { 3'd0, ~joystick2 };
        2: cab_dout <= { 4'hf, ~cab_1p, ~coin };
        3: cab_dout <= 8'hf0;
        4: cab_dout <= dipsw[ 7:0];
        5: cab_dout <= dipsw[15:8];
        default: cab_dout <= 8'hff;
    endcase
end

always @(posedge clk) begin
    if( rst ) begin
        nmion <= 0;
    end else if( io_cs && mewr && main_addr[2:1]==0 ) begin
        nmion <= cpu_dout[0];
    end
end

jtbombjack_vreg_mmr u_vreg(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .cs         ( vreg_cs    ),
    .addr       ( vreg_addr  ),
    .rnw        ( 1'b0       ),
    .din        ( cpu_dout   ),
    .dout       (            ),
    .objlo      ( objlo      ),
    .objhi      ( objhi      ),
    .bgsel      ( bgsel      ),
    .flip       ( flip       ),
    .ioctl_addr ( ioctl_addr ),
    .ioctl_din  ( ioctl_din  ),
    .debug_bus  ( 8'd0       ),
    .st_dout    (            )
);

jtframe_edge #(.QSET(0)) u_nmi(
    .rst    ( rst      ),
    .clk    ( clk      ),
    .edgeof ( nmi_edge ),
    .clr    ( ~nmion   ),
    .q      ( nmi_n    )
);

jtframe_sysz80 u_cpu(
    .rst_n    ( ~rst      ),
    .clk      ( clk       ),
    .cen      ( bus_cen   ),
    .cpu_cen  (           ),
    .int_n    ( 1'b1      ),
    .nmi_n    ( nmi_n     ),
    .busrq_n  ( 1'b1      ),
    .m1_n     (           ),
    .mreq_n   ( mreq_n    ),
    .iorq_n   (           ),
    .rd_n     (           ),
    .wr_n     ( wr_n      ),
    .rfsh_n   ( rfsh_n    ),
    .halt_n   (           ),
    .busak_n  (           ),
    .A        ( main_addr ),
    .cpu_din  ( cpu_din   ),
    .cpu_dout ( cpu_dout  ),
    .ram_dout (           ),
    .ram_cs   ( 1'b0      ),
    .rom_cs   ( rom_cs    ),
    .rom_ok   ( rom_ok    )
);
`else
assign main_addr = 0;
assign cpu_dout  = 0;
assign ram_we    = 0;
assign vram_we   = 0;
assign oram_we   = 0;
assign pal_we    = 0;
assign latch_we  = 0;
initial rom_cs   = 0;

jtbombjack_vreg_mmr u_vreg(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .cs         ( 1'b0       ),
    .addr       ( 2'd0       ),
    .rnw        ( 1'b0       ),
    .din        ( 8'd0       ),
    .dout       (            ),
    .objlo      ( objlo      ),
    .objhi      ( objhi      ),
    .bgsel      ( bgsel      ),
    .flip       ( flip       ),
    .ioctl_addr ( ioctl_addr ),
    .ioctl_din  ( ioctl_din  ),
    .debug_bus  ( 8'd0       ),
    .st_dout    (            )
);
`endif
endmodule
