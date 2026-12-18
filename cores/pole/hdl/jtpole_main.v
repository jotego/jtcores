/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Z80 subsystem (sheets 6A, 6B, 8A, 8B). See doc/cpu.md

module jtpole_main(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,        // hdump[0] is 1H, the 3.072 MHz Z80 clock
    input      [ 8:0] vdump,        // vdump[6] is 64V (IRQ), vdump[7] is 128V
    input             lvbl,         // 51XX TC is VBLANK
    input             dip_pause,
    // cabinet
    input      [ 6:0] joystick1,    // buttons: 4 Gas, 5 Brake, 6 Gear (JTFRAME_LEVER)
    input      [ 3:0] cab_1p,
    input      [ 3:0] coin,
    input      [ 1:0] dial_x,       // steering: ST1/ST2 into the 53XX
    input      [15:0] triggers,
    input      [15:0] joyana_r1,
    input             service,
    input             dip_test,
    input      [23:0] dipsw,        // DSWA 7-0, DSWB 15-8, IN0 23-16 (bit 22: gear indicator, bit 21: steering)
    // LS259 8E (A000-A007, data bit 0)
    output            resb,         // bit 4: low holds sub1 (Microprocessor B) in reset
    output            resa,         // bit 5: low holds sub2 (Microprocessor A) in reset
    output            iosel,        // bit 1: low resets the 51/52/53/54 MCUs
    output            clson,        // bit 2: sound enable
    output            chacl_we,     // bit 7 write strobe, data in z_dout[0]
    // engine latches, cleared while clson is low
    output reg [ 5:0] xsound,       // A200: bit 0 enable, bits 5-1 pitch low
    output reg [ 5:0] xson,         // A300: pitch high
    // 06XX to the 52XX and 54XX
    output     [ 7:0] n06_dout,
    output     [ 1:0] n06_cs,       // chip selects (MCU IRQ). Bit 0 52XX, bit 1 54XX
    output     [ 1:0] n06_wr,       // write strobes, same order
    // shared bus, Z80 side: D7-0 of the video RAMs
    output     [15:0] z_addr,
    output     [ 7:0] z_dout,
    output reg        z_cs,         // 4000-5FFF
    output            z_rnw,
    input      [ 7:0] z_din,
    input             z_wait_n,     // WREQSYS
    // ROM
    output     [13:0] rom_addr,
    output reg        rom_cs,
    input             rom_ok,
    input      [ 7:0] rom_data,
    // battery RAM 6116 7E
    output     [10:0] nvram_addr,
    output     [ 7:0] nvram_din,
    output            nvram_we,
    input      [ 7:0] nvram_dout,
    // sound RAM, Z80 port
    output     [ 9:0] sndram_addr,
    output     [ 7:0] sndram_din,
    output            sndram_we,
    input      [ 7:0] sndram_dout,
    // MCU programs
    output     [ 9:0] mcu51_addr,
    input      [ 7:0] mcu51_data,
    output     [ 9:0] mcu53_addr,
    input      [ 7:0] mcu53_data,
    // debug
    input      [ 7:0] debug_bus,
    output reg [ 7:0] st_dout
);

wire [15:0] A;
wire [ 7:0] cpu_dout, io_dout, ready, adc_q, st_cus;
wire        mreq_n, iorq_n, rd_n, wr_n, rfsh_n, m1_n, int_n, nmi_n, cpu_cen,
            tstart, wdog, mem, rd, wr, n06_we, adc_we, adc_rd, adc_intr_n;
wire        z80_cen, rst_zn;
reg  [ 7:0] cpu_din, latch;
reg         nvram_cs, snd_cs, n06_cs_d, n06_cs_c, ready_cs, latch_cs, wdog_cs,
            eng0_cs, eng1_cs, adc_cs, irq_n, v64_l, run, wr_l, io_l,
            rst_z, rst_zl, lvbl_ps;

// Z80 board reset: power-up or watchdog. NOMAIN holds every CPU in reset
always @(posedge clk) begin
`ifdef NOMAIN
    rst_z <= 1;
`else
    rst_z <= rst | wdog;
`endif
    rst_zl <= rst_z;
end

assign mem      = ~mreq_n & rfsh_n;
assign rd       = ~rd_n;
assign wr       = ~wr_n;
assign rom_addr = A[13:0];
assign z_addr   = A;
assign z_dout   = rst_z ? 8'd0 : cpu_dout;   // CHACL copy cleared on reset
assign z_rnw    = wr_n;
assign nvram_addr  = A[10:0];
assign nvram_din   = cpu_dout;
assign sndram_addr = A[9:0];
assign sndram_din  = cpu_dout;
assign resb     = latch[4];
assign resa     = latch[5];
assign iosel    = latch[1];
assign clson    = latch[2];
assign int_n    = irq_n;
assign rst_zn   = ~rst_z;
// 06XX, 51XX, 53XX and ADC0804 strobes (track B, modules/jtnamco)
assign n06_we   = (n06_cs_d | n06_cs_c) & wr & ~wr_l;
assign adc_we   = adc_cs & wr & ~io_l;
assign adc_rd   = adc_cs & rd & ~io_l;

// PAL-3 7C and LS138 8D decoding (plan 2.4, pp.cpp:435-460)
always @* begin
    rom_cs   = mem && rd && A[15:12]<4'h3;
    z_cs     = mem && (rd || wr) && A[15:13]==3'b010;
    nvram_cs = mem && A[15:12]==4'h3;
    snd_cs   = mem && A[15:12]==4'h8;
    n06_cs_d = mem && A[15:12]==4'h9 && !A[8];
    n06_cs_c = mem && A[15:12]==4'h9 &&  A[8];
    ready_cs = mem && A[15:12]==4'hA && A[9:8]==0 && rd;
    latch_cs = mem && A[15:12]==4'hA && A[9:8]==0 && wr;
    wdog_cs  = mem && A[15:12]==4'hA && A[9:8]==1 && wr;
    eng0_cs  = mem && A[15:12]==4'hA && A[9:8]==2 && wr;
    eng1_cs  = mem && A[15:12]==4'hA && A[9:8]==3 && wr;
    adc_cs   = ~iorq_n && m1_n && A[7:0]==0;
end

assign nvram_we  = nvram_cs & wr & ~wr_l;
assign sndram_we = snd_cs   & wr & ~wr_l;

always @(posedge clk) begin
    wr_l <= wr & mem;
    io_l <= adc_cs;
end

always @* begin
    cpu_din = rom_cs              ? rom_data    :
              nvram_cs            ? nvram_dout  :
              z_cs                ? z_din       :
              snd_cs              ? sndram_dout :
              n06_cs_d | n06_cs_c ? io_dout     :
              ready_cs            ? ready       :
              adc_cs              ? adc_q       : 8'h00;
end

// LS259 8E, cleared by RESET (and the watchdog). The CHACL copy in the
// jtpole_bus registers follows: a write of 0 when the reset starts
assign chacl_we = (latch_cs && !wr_l && A[2:0]==7) || (rst_z && !rst_zl);

always @(posedge clk) begin
    if( rst_z ) begin
        latch <= 0;
    end else if( latch_cs && !wr_l ) begin
        latch[A[2:0]] <= cpu_dout[0];
    end
end

// engine latches A200/A300, held clear while CLSON (LS259 bit 2) is low, as
// the clear inputs of the board latches (sheet 9B)
always @(posedge clk) begin
    if( rst_z || !clson ) begin
        xsound <= 0;
        xson   <= 0;
    end else begin
        if( eng0_cs && !wr_l ) xsound <= cpu_dout[5:0];
        if( eng1_cs && !wr_l ) xson   <= cpu_dout[5:0];
    end
end

// IRQ (sheet 6A, LS74 6C): D=GND, clocked by 64V, preset by IRQON=0
always @(posedge clk) begin
    v64_l <= vdump[6];
    if( !latch[0] )
        irq_n <= 1;
    else if( vdump[6] && !v64_l )
        irq_n <= 0;
end

// READY buffer 8F: bit 1 is 128V (not inverted as in MAME), bit 3 ADC /INTR
assign ready = { 4'hf, adc_intr_n, 1'b1, vdump[7], 1'b1 };

always @(posedge clk) begin
    case( debug_bus[1:0] )
        0: st_dout <= latch;
        1: st_dout <= { 2'd0, adc_intr_n, wdog, irq_n, nmi_n, z_wait_n, run };
        2: st_dout <= A[15:8];
        3: st_dout <= st_cus;
    endcase
end

// Watchdog (LS161 6A counts 128V). Pause stops the Z80, so it must not count
always @(posedge clk) lvbl_ps <= lvbl & dip_pause;

// Z80 clock: one T-state per CCK, starting when hdump becomes even (as in
// jtpole_tstate); pause stops whole T-states
assign tstart  = pxl_cen & hdump[0];
assign z80_cen = tstart & run;

always @(posedge clk) begin
    if( rst ) run <= 0;
    else if( tstart ) run <= dip_pause;
end

jtpole_cus u_cus(
    .rst        ( rst_z     ),
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .hdump      ( hdump     ),
    .lvbl       ( lvbl      ),
    .dip_pause  ( dip_pause ),
    // LS259 8E
    .iosel      ( iosel     ),
    .gasel      ( latch[3]  ),
    .sb0        ( latch[6]  ),
    // 06XX
    .cpu_a8     ( A[8]      ),
    .n06_we     ( n06_we    ),
    .cpu_dout   ( cpu_dout  ),
    .n06_din    ( io_dout   ),
    .nmi_n      ( nmi_n     ),
    // ADC
    .adc_we     ( adc_we    ),
    .adc_rd     ( adc_rd    ),
    .adc_dout   ( adc_q     ),
    .adc_intr_n ( adc_intr_n),
    // cabinet
    .joystick1  ( joystick1 ),
    .coin       ( coin      ),
    .service    ( service   ),
    .dip_test   ( dip_test  ),
    .dial_x     ( dial_x    ),
    .triggers   ( triggers  ),
    .joyana_r1  ( joyana_r1 ),
    .dipsw      ( dipsw     ),
    .coin_cnt   (           ),
    // 52XX/54XX
    .n06_dout   ( n06_dout  ),
    .n06_cs     ( n06_cs    ),
    .n06_wr     ( n06_wr    ),
    // MCU programs
    .mcu51_addr ( mcu51_addr),
    .mcu51_data ( mcu51_data),
    .mcu53_addr ( mcu53_addr),
    .mcu53_data ( mcu53_data),
    .debug_bus  ( debug_bus ),
    .st_dout    ( st_cus    )
);

jtframe_watchdog #(.W(4)) u_wdog(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .lvbl       ( lvbl_ps   ),
    .clr        ( wdog_cs   ),
    .wdog       ( wdog      )
);

jtframe_z80wait #(1) u_wait(
    .rst_n      ( rst_zn    ),
    .clk        ( clk       ),
    .cen_in     ( z80_cen   ),
    .cen_out    ( cpu_cen   ),
    .gate       (           ),
    .iorq_n     ( iorq_n    ),
    .mreq_n     ( mreq_n    ),
    .busak_n    ( 1'b1      ),
    .dev_busy   ( 1'b0      ),
    .rom_cs     ( rom_cs    ),
    .rom_ok     ( rom_ok    )
);

jtframe_z80 u_cpu(
    .rst_n      ( rst_zn    ),
    .clk        ( clk       ),
    .cen        ( cpu_cen   ),
    .wait_n     ( z_wait_n  ),
    .int_n      ( int_n     ),
    .nmi_n      ( nmi_n     ),
    .busrq_n    ( 1'b1      ),
    .m1_n       ( m1_n      ),
    .mreq_n     ( mreq_n    ),
    .iorq_n     ( iorq_n    ),
    .rd_n       ( rd_n      ),
    .wr_n       ( wr_n      ),
    .rfsh_n     ( rfsh_n    ),
    .halt_n     (           ),
    .busak_n    (           ),
    .A          ( A         ),
    .din        ( cpu_din   ),
    .dout       ( cpu_dout  )
);

/* verilator lint_off UNUSEDSIGNAL */
wire unused = &{ cab_1p, debug_bus[7:2] };
/* verilator lint_on UNUSEDSIGNAL */

`ifdef SIMULATION
// With POLE_TRACE, every Z80 instruction goes to main.trace as "frame pc"
integer frame=0;
reg     lvbl_l=0, m1_l=1;
always @(posedge clk) begin
    lvbl_l <= lvbl;
    if( lvbl_l && !lvbl ) frame <= frame + 1;
end
`ifdef POLE_TRACE
// one line per M1 cycle, written when M1 ends; interrupt acknowledge cycles
// (M1 with IORQ) are left out
integer ftz;
reg [15:0] m1_pc;
reg        m1_ack;
initial ftz = $fopen("main.trace","w");
always @(posedge clk) begin
    m1_l <= m1_n;
    if( !m1_n &&  m1_l ) begin m1_pc <= A; m1_ack <= 0; end
    if( !m1_n && !iorq_n ) m1_ack <= 1;
    // flushed at once: the harness forks, and a child would write a copy of
    // any buffered data into the file
    if(  m1_n && !m1_l && !m1_ack ) begin $fdisplay(ftz,"%0d %04X", frame, m1_pc); $fflush(ftz); end
end
`endif
`endif

endmodule
