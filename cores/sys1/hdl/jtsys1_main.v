/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// Sega System 2 main CPU board
// Z80 (MC-8123 on the IC90 pin header for encrypted games)
// clocked from the 20 MHz crystal: /5 normally, /6 while M1 is low
module jtsys1_main(
    input             rst,
    input             clk,
    input             cen20,
    input             enc_en,
    input             opc_en,    // bootlegs with opcodes in the other ROM half
    input       [2:0] crp_sel,   // Sega 315-51xx encryption (jtsys1_crp2)
    input       [3:0] cpt_sel,   // Sega 315-50xx encryption (jtsys1_crpt)
    input             sys1,      // System 1 board
    input             pio,       // Z80 PIO instead of the 8255
    input       [1:0] bank_mode, // 0: bits 3,2  1: none  2: bits 6,2
    input             dial_en,   // Block Gal: dials on ports 0 and 4
    input       [1:0] dial_x,
    input       [1:0] dial_y,
    input             mcu_en,    // 8751 MCU (Choplifter, Shooting Master)
    input             gun,       // Shooting Master light gun ports
    input             twin,      // Water Match: two joysticks per player
    input             mjkey,     // DakkoChan House key matrix
    input             cen_mcu,   // 8 MHz
    input             vint,      // interrupt from PAL IC11
    input             vram_rel,  // VRAM access slot (IC42 taps)
    input             dip_pause,

    // cabinet
    input       [3:0] cab_1p,
    input       [3:0] coin,
    input       [8:0] joystick1,
    input       [8:0] joystick2,
    input      [15:0] joyana_r1,
    input      [15:0] joyana_r2,
    input             dip_test,
    input             service,
    input      [15:0] dipsw,
    input       [8:0] gun_x,
    input       [8:0] gun_y,
    // DakkoChan House key matrix: row select and its keys (active low)
    output reg  [2:0] mj_row,
    input       [7:0] mj_keys,

    // ROM
    output     [17:0] rom_addr,
    output reg        rom_cs,
    input       [7:0] rom_data,
    input             rom_ok,

    // 8751 program ROM
    output     [11:0] mcu_rom_addr,
    input       [7:0] mcu_rom_data,

    // MC-8123 key
    output     [12:0] key_addr,
    input       [7:0] key_data,

    // RAM
    output     [15:0] main_addr,
    output      [7:0] cpu_dout,
    output            ram_we,
    input       [7:0] ram_dout,
    output reg        oram_cs,   // also read by the sprite chips (/OBJ)
    output            oram_we,
    input       [7:0] oram_dout,
    output            pal_we,
    input       [7:0] pal_dout,
    output     [13:1] vram_addr,
    output      [1:0] vram_we,
    input      [15:0] vram_dout,

    // collision registers
    output reg        col_cs,
    output            col_we,
    input       [7:0] col_dout,

    // video control
    output            flip,
    output            blank,
    output            plychg,
    output            pal_cpu,

    // sound
    output      [7:0] snd_latch,
    output            snd_nmi_n,
    input             snd_ack,
    output            mute
);
`ifndef NOMAIN
wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, mewr, int_n,
            cpu_cen, rom_good, vr, halt, busak_n, mcu_busrq, mcu_int_n,
            mcu_wr, mcu_acc, mcu_bus, intack, bus_mreq_n, bus_iorq_n,
            bus_rd_n, bus_wr_n, bus_rfsh_n, bus_m1_n, z80_rom_cs;
wire [ 7:0] ppi_dout, porta, portb, portc, dec_dout, crp_dout, cpt_dout,
            mcu_dout, bus_dout, z80_dout;
wire [15:0] A, mcu_addr, bA;
wire [ 1:0] mcu_mode;
reg  [ 7:0] mcu_din, gun_out, gunx, guny;
reg  [ 2:0] mcu_cnt;
reg  [ 1:0] mcu_okcnt;
reg         mcu_done, mcu_strobe, mcu_rst, trig, trig_l, busrq;
wire [16:0] dat_addr;
wire [ 7:0] vport;
reg  [ 7:0] pio_a, pio_b;
reg         ardy, pio_cs, ack_l;
reg  [ 7:0] cpu_din, cab_dout;
reg  [ 2:0] ccnt;
reg  [11:0] clr_addr;
reg         ram_cs, pal_cs, vram_cs, ppi_cs, io_cs,
            rom_ok2, vr_l, vr_halt, cen_m1;
wire        dec_ok, dec_en;

// key value 0 (FF in the inverted key file) leaves the byte unencrypted
assign dec_en = enc_en && key_data!=8'hff;

// MCU accesses (MOVX) take the Z80 bus while BUSAK is low. The MCU can
// only reach the ROM banks (mode 1) by reading them
assign mcu_bus    = mcu_en && !busak_n;
assign bA         = mcu_bus ? mcu_addr : A;
assign bus_dout   = mcu_bus ? mcu_dout : z80_dout;
assign bus_mreq_n = mcu_bus ? !(mcu_strobe && mcu_mode[1]==0) : mreq_n;
assign bus_iorq_n = mcu_bus ? !(mcu_strobe && mcu_mode==2)    : iorq_n;
assign bus_rd_n   = mcu_bus ? !(mcu_strobe && !mcu_wr)        : rd_n;
assign bus_wr_n   = mcu_bus ? !(mcu_strobe &&  mcu_wr && mcu_mode!=1) : wr_n;
assign bus_rfsh_n = mcu_bus | rfsh_n;
assign bus_m1_n   = mcu_bus | m1_n;
assign intack     = !m1_n && !iorq_n;
assign z80_rom_cs = rom_cs && !mcu_bus;

// The work RAM is cleared during reset, like MAME's. Water Match never clears
// C000-C0FF and ignores the coins when C0A0 is not zero (FF in test mode)
assign main_addr = rst ? { 4'hc, clr_addr } : bA;
assign cpu_dout  = rst ? 8'd0 : bus_dout; // memory writes from the Z80 or the MCU
assign mewr      = !bus_mreq_n && bus_rfsh_n && !bus_wr_n;
assign ram_we    = rst | (ram_cs & mewr);
assign oram_we   = oram_cs & mewr;
assign pal_we    = pal_cs  & mewr;
assign vram_we   = {2{vram_cs & mewr}} & { bA[0], ~bA[0] };
assign col_we    = col_cs  & mewr;
// VRAM bank from port C bits 2:1
// System 1 has two VRAM pages and no VRAM banking
assign vram_addr = { sys1 ? 2'd0 : portc[2:1], bA[11:1] };
// ROM banking with bits 3:2 of port B (MAME's init_bank0c)
// MCU mode 1 reads the banked ROM area directly (MAME's offset+0x10000)
assign dat_addr  = mcu_bus && mcu_mode==1 ? { 1'b1, mcu_addr } :
                   bank_mode==1 ? { 1'b0, bA } :
                   !bA[15]      ? { 2'd0, bA[14:0] } :
                   bank_mode==2 ? { 1'b1, vport[6], vport[2], bA[13:0] } :
                                  { 1'b1, vport[3:2], bA[13:0] };
// Bootlegs: three 64 kB EPROMs for 0000-7FFF, banks 0-1 and banks 2-3, each
// with the opcodes in its lower half and the data in the upper half
assign rom_addr  = opc_en ? { dat_addr[16]&dat_addr[15], dat_addr[16]&~dat_addr[15],
                              m1_n, dat_addr[14:0] } : { 1'b0, dat_addr };
// video control port: 8255 port B or Z80 PIO port B
assign vport     = pio ? pio_b : portb;
assign snd_latch = pio ? pio_a : porta;
assign snd_nmi_n = pio ? ~ardy : portc[7];
// MUTE (8255 PC0) has the inverted sense in System 2
assign mute      = pio ? 1'b0 : sys1 ? portc[0] : ~portc[0];
assign flip      = vport[7];
assign blank     = vport[4];
// PROM A7 is PLYCHG on the System 2 board. MAME ties it to 0 for System 1
assign plychg    = !sys1 && vport[5];
assign pal_cpu   = pal_cs;
assign rom_good  = enc_en ? dec_ok : rom_ok2 & rom_ok; // jtsys1_crp2 has one clock of latency too
assign vr        = !mreq_n && A[15:12]==4'he && !mcu_bus;

always @* begin
    rom_cs  = 0;
    ram_cs  = 0;
    oram_cs = 0;
    pal_cs  = 0;
    vram_cs = 0;
    col_cs  = 0;
    if( mcu_bus && mcu_mode==1 ) begin
        rom_cs = mcu_strobe;
    end else if( !bus_mreq_n && bus_rfsh_n ) begin
        if( bA[15:14]!=3 ) rom_cs = 1;
        else case( bA[13:12] )
            0: ram_cs = 1;
            1: if( bA[11] ) pal_cs = 1; else oram_cs = 1;
            2: vram_cs = 1;
            3: col_cs  = 1;
        endcase
    end
    io_cs  = !bus_iorq_n && bus_m1_n && bA[4:2]!=5 && (bA[4:3]!=3 || gun);
    ppi_cs = !bus_iorq_n && bus_m1_n && bA[4:2]==5;
    pio_cs = !bus_iorq_n && bus_m1_n && bA[4:3]==3 && pio;
end

// Block Gal: the dials are read as 8-bit counts in ports 0 (1P) and 4 (2P)
// the buttons are in bits 6 and 7 of the system port and SWA moves to 0D
wire [7:0] dial_dout;

jt4701 u_dial(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .x_in       ( { dial_x[0], dial_x[1] } ),
    .y_in       ( { dial_y[0], dial_y[1] } ),
    .rightn     ( 1'b1      ),
    .leftn      ( 1'b1      ),
    .middlen    ( 1'b1      ),
    .x_rst      ( 1'b0      ),
    .y_rst      ( 1'b0      ),
    .csn        ( 1'b1      ),
    .uln        ( 1'b0      ),
    .xn_y       ( bA[2]     ),
    .cfn        (           ),
    .sfn        (           ),
    .dir        (           ),
    .dout       ( dial_dout )
);

// Water Match: right stick (active low: left, right, up, down), from buttons
// 2-5 or the right analog stick. Button 1 is TURN, in the system port
function [3:0] rstick( input [8:5] joy, input [15:0] ana );
    rstick = { joy[6], joy[5], joy[7], joy[8] } & ~{
        ana[ 7] & ~ana[ 6], ~ana[ 7] & ana[ 6],   // X: -80/-41, 40/7F
        ana[15] & ~ana[14], ~ana[15] & ana[14] }; // Y: negative is up
endfunction

always @(posedge clk) begin
    if( dial_en ) case( bA[4:2] )
        0,1: cab_dout <= dial_dout;
        2: cab_dout <= { joystick2[4], joystick1[4], cab_1p[1:0], service, 1'b1, coin[1:0] };
        3: cab_dout <= bA[0] ? dipsw[7:0] : 8'hff;
        4: cab_dout <= dipsw[15:8];
        default: cab_dout <= 8'hff;
    endcase else if( mjkey && bA[4:3]==0 ) begin
        // DakkoChan House: keys of the selected row (0) and row select (4)
        cab_dout <= bA[2] ? ~(8'd1<<mj_row) : mj_keys;
    end else if( twin && bA[4:3]==0 ) begin
        cab_dout <= bA[2] ? { joystick2[1:0], joystick2[3:2], rstick(joystick2[8:5], joyana_r2) } :
                            { joystick1[1:0], joystick1[3:2], rstick(joystick1[8:5], joyana_r1) };
    end else case( bA[4:2] )
        // Shooting Master has no joystick: the trigger is only read at port 12
        0: cab_dout <= gun ? 8'hff : { joystick1[1], joystick1[0], joystick1[3], joystick1[2],
                         1'b1, joystick1[4], joystick1[5], joystick1[6] };
        1: cab_dout <= gun ? 8'hff : { joystick2[1], joystick2[0], joystick2[3], joystick2[2],
                         1'b1, joystick2[4], joystick2[5], joystick2[6] };
        2: cab_dout <= { twin ? { joystick2[4], joystick1[4] } : 2'b11, cab_1p[1:0], service, dip_test, coin[1:0] };
        3: cab_dout <= bA[0] ? dipsw[15:8] : dipsw[7:0];
        // Shooting Master: gun output latch (10) and trigger latch (12)
        4: cab_dout <= !gun ? dipsw[15:8] : bA[1] ? { 1'b1, ~trig, 6'h3f } : gun_out;
        // rotary switches SW1 (gun Y offset) and SW2 (gun X offset), MAME's defaults
        6: cab_dout <= 8'h68;
        7: cab_dout <= bA[0] ? guny : gunx;
        default: cab_dout <= 8'hff;
    endcase
end

always @(posedge clk) begin
    rom_ok2 <= rom_ok;
    cpu_din <= rom_cs  ? (crp_sel!=0 ? crp_dout : cpt_sel!=0 ? cpt_dout : dec_dout) :
               ram_cs  ? ram_dout  :
               oram_cs ? oram_dout :
               pal_cs  ? pal_dout  :
               vram_cs ? (bA[0] ? vram_dout[15:8] : vram_dout[7:0]) :
               col_cs  ? col_dout  :
               ppi_cs  ? ppi_dout  :
               pio_cs  ? (bA[0] ? pio_b : pio_a) :
               io_cs   ? cab_dout  : 8'hff;
end

// Minimal Z80 PIO (System 1): port A to the sound CPU, port B video control.
// Writing port A raises ARDY, which drives the sound CPU NMI, and the sound
// CPU read strobes it low again. Control writes are ignored
always @(posedge clk) begin
    if( rst ) begin
        pio_a <= 0;
        pio_b <= 0;
        ardy  <= 0;
        ack_l <= 0;
    end else begin
        ack_l <= snd_ack;
        if( snd_ack && !ack_l ) ardy <= 0;
        if( pio_cs && !wr_n && !A[1] ) begin
            if( A[0] ) pio_b <= z80_dout;
            else begin
                pio_a <= z80_dout;
                ardy  <= 1;
            end
        end
    end
end

always @(posedge clk) clr_addr <= rst ? clr_addr + 12'd1 : 12'd0;

// VRAM access halt (Choplifter sheet 1): the falling edge of /VR (E000-EFFF
// decode, refresh cycles not excluded) sets IC46b, which stops the LS161 of
// the CPU clock divider. The next release slot from the LS164 shift register
// (every 4 pixel clocks) clears it
always @(posedge clk) begin
    vr_l <= vr;
    if( rst )
        vr_halt <= 0;
    else if( vram_rel )
        vr_halt <= 0;
    else if( vr & ~vr_l )
        vr_halt <= 1;
end

assign halt = vr_halt | (vr & ~vr_l);

// 20 MHz divided by 5, or by 6 during M1 (IC40 LS161 loads 1,0,1,/M1)
always @(posedge clk) begin
    cen_m1 <= 0;
    if( rst ) begin
        ccnt <= 0;
    end else if( cen20 && !halt && dip_pause ) begin
        if( ccnt >= (m1_n ? 3'd4 : 3'd5) ) begin
            ccnt   <= 0;
            cen_m1 <= 1;
        end else begin
            ccnt <= ccnt + 3'd1;
        end
    end
end

// PAL IC11 pin 15 holds /INT low for the whole line DF. The acknowledge
// cycle does not clear it. On MCU boards it goes to the 8751 INT0 and the
// Z80 /INT comes from P1.0
assign int_n = mcu_en ? mcu_int_n : ~vint;

// DakkoChan House: the rising edge of 8255 PB1 moves the key matrix to the
// next of its seven rows (MAME's dakkochn_state::videomode_w)
reg mj_clk_l;

always @(posedge clk) begin
    mj_clk_l <= vport[1];
    if( rst || !mjkey ) begin
        mj_row <= 0;
    end else if( vport[1] && !mj_clk_l ) begin
        mj_row <= mj_row==6 ? 3'd0 : mj_row + 3'd1;
    end
end

// Shooting Master gun. MAME: the trigger latch is set by pressing the trigger
// while bit 0 of the output latch is high, and cleared by a low bit 0.
// X covers the 256 visible pixels. The gun board (Shooting Master sheet 12)
// measures the position with the down counters of an 8253, so Y goes from F0
// at the top to 11 at the bottom (MAME's PORT_REVERSE)
always @(posedge clk) begin
    gunx  <= gun_x[8:1]==8'hff ? 8'hfe : gun_x[8:1];
    guny  <= 8'hf0 - gun_y[7:0];
    trig_l <= ~joystick1[4];
    if( rst ) begin
        gun_out <= 0;
        trig    <= 0;
    end else begin
        if( io_cs && !bus_wr_n && bA[4:1]==4'b1000 ) gun_out <= bus_dout;
        if( !gun_out[0] ) trig <= 0;
        else if( ~joystick1[4] && !trig_l ) trig <= 1;
    end
end

// MCU bus access. The MCU stops until the access is done. The strobes are
// active for at least four clocks and reads wait for the ROM data
always @(posedge clk) begin
    mcu_rst <= rst | ~mcu_en;
    // mode 3 selects nothing: the access does not need the Z80 bus
    busrq   <= mcu_en & (mcu_busrq | (mcu_acc & ~mcu_done & (mcu_mode!=3)));
end

always @(posedge clk) begin
    if( mcu_rst ) begin
        mcu_done   <= 0;
        mcu_strobe <= 0;
        mcu_cnt    <= 0;
        mcu_okcnt  <= 0;
        mcu_din    <= 8'hff;
    end else begin
        if( !mcu_acc ) begin
            mcu_done   <= 0;
            mcu_strobe <= 0;
            mcu_cnt    <= 0;
            mcu_okcnt  <= 0;
        end else if( mcu_mode==3 && !mcu_done ) begin
            mcu_din  <= 8'hff;
            mcu_done <= 1;
        end else if( mcu_bus && !mcu_done ) begin
            mcu_strobe <= 1;
            if( mcu_strobe && mcu_cnt!=7 ) mcu_cnt <= mcu_cnt + 3'd1;
            if( mcu_cnt>=4 && (!rom_cs || rom_good) ) begin
                mcu_okcnt <= mcu_okcnt + 2'd1;
                if( mcu_okcnt==2 ) begin
                    mcu_din    <= cpu_din;
                    mcu_done   <= 1;
                    mcu_strobe <= 0;
                end
            end
        end
    end
end

jtmc8123 u_dec(
    .clk        ( clk       ),
    .m1_n       ( m1_n      ),
    .a          ( A         ),
    .enc_en     ( dec_en    ),
    .enc        ( rom_data  ),
    .rom_ok     ( rom_ok2   ),
    .dec        ( dec_dout  ),
    .dec_ok     ( dec_ok    ),
    .key_addr   ( key_addr  ),
    .key_data   ( ~key_data ) // the key file is stored inverted
);

jtsys1_crp2 u_crp(
    .clk        ( clk       ),
    .sel        ( crp_sel   ),
    .m1_n       ( m1_n      ),
    .a          ( A         ),
    .enc        ( rom_data  ),
    .dec        ( crp_dout  )
);

jtsys1_crpt u_crpt(
    .clk        ( clk       ),
    .sel        ( cpt_sel   ),
    .m1_n       ( m1_n      ),
    .a          ( A         ),
    .enc        ( rom_data  ),
    .dec        ( cpt_dout  )
);

jtsys1_mcu u_mcu(
    .rst        ( mcu_rst   ),
    .clk        ( clk       ),
    .cen        ( cen_mcu   ),
    .int0n      ( ~vint     ),
    .int1n      ( portb[6]  ),
    .intack     ( intack    ),
    .rom_addr   ( mcu_rom_addr ),
    .rom_data   ( mcu_rom_data ),
    .busrq      ( mcu_busrq ),
    .z80_int_n  ( mcu_int_n ),
    .mode       ( mcu_mode  ),
    .x_addr     ( mcu_addr  ),
    .x_dout     ( mcu_dout  ),
    .x_wr       ( mcu_wr    ),
    .x_acc      ( mcu_acc   ),
    .x_din      ( mcu_din   ),
    .x_done     ( mcu_done  )
);

jt8255 u_ppi(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .addr       ( bA[1:0]   ),
    .din        ( bus_dout  ),
    .dout       ( ppi_dout  ),
    .rdn        ( bus_rd_n  ),
    .wrn        ( bus_wr_n  ),
    .csn        ( ~ppi_cs   ),
    .porta_din  ( 8'hff     ),
    .portb_din  ( 8'hff     ),
    .portc_din  ( { 1'b1, ~snd_ack, 6'h3f } ),
    .porta_dout ( porta     ),
    .portb_dout ( portb     ),
    .portc_dout ( portc     )
);

jtframe_z80_devwait #(.RECOVERY(1),.CLR_INT(0)) u_cpu(
    .rst_n      ( ~rst      ),
    .clk        ( clk       ),
    .cen        ( cen_m1    ),
    .cpu_cen    ( cpu_cen   ),
    .int_n      ( int_n     ),
    .nmi_n      ( 1'b1      ),
    .busrq_n    ( ~busrq    ),
    .m1_n       ( m1_n      ),
    .mreq_n     ( mreq_n    ),
    .iorq_n     ( iorq_n    ),
    .rd_n       ( rd_n      ),
    .wr_n       ( wr_n      ),
    .rfsh_n     ( rfsh_n    ),
    .halt_n     (           ),
    .busak_n    ( busak_n   ),
    .A          ( A         ),
    .din        ( cpu_din   ),
    .dout       ( z80_dout  ),
    .rom_cs     ( z80_rom_cs),
    .rom_ok     ( rom_good  ),
    .dev_busy   ( 1'b0      )
);
`else
assign main_addr = 0;
assign cpu_dout  = 0;
assign ram_we    = 0;
assign oram_we   = 0;
assign pal_we    = 0;
assign vram_we   = 0;
assign vram_addr = 0;
assign col_we    = 0;
assign rom_addr  = 0;
assign key_addr  = 0;
assign mcu_rom_addr = 0;
assign snd_latch = 0;
assign snd_nmi_n = 1;
initial mj_row   = 0;
assign mute      = 0;
assign flip      = 0;
assign blank     = 0;
assign plychg    = 0;
assign pal_cpu   = 0;
initial rom_cs   = 0;
initial col_cs   = 0;
initial oram_cs  = 0;
`endif
endmodule
