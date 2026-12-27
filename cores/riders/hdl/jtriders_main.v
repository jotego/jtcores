/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-7-2024 */

module jtriders_main(
    input                rst,
    input                clk, // 48 MHz
    input                lgtnfght, glfgreat, tmnt2, ssriders, blswhstl,
    input                LVBL, dma_bsy,
    input                cpu_n,       // low when CPU can access video RAM

    output        [19:1] main_addr,
    output        [ 1:0] ram_dsn, lmem_we,
    output        [15:0] bus_din,
    input                riders_brn,
    input                riders_bgackn,
    output               BGn,
    // 8-bit interface
    output               cpu_we,
    output reg           pal_cs,
    output reg           pcu_cs,
    output reg           psreg_cs, psac_bank,
    // Sound interface
    output               snd_wrn,   // K053260 (PCM sound)
    input         [ 7:0] snd2main,  // K053260 (PCM sound)
    output reg           sndon,     // irq trigger

    // TMNT sprite chip
    output               tmnt_cs,
    input                tmnt_asn,
    input         [23:1] tmnt_addr,
    input         [15:0] tmnt_din,
    output        [15:0] tmnt_dout,
    input         [ 1:0] tmnt_dsn,
    input                tmnt_wrn,
    output               tmnt_dtack_n,

    input                tmnt_brn,
    input                tmnt_bgackn,

    output reg           rom_cs,
    output reg           ram_cs,
    output reg           vram_cs,
    output reg           obj_cs,

    input         [15:0] oram_dout,
    input         [15:0] prot_dout, lmem_dout,
    input         [ 7:0] vram_dout, platch,
    input         [15:0] pal_dout,
    input         [15:0] ram_dout,
    input         [15:0] rom_data,
    input                rom_ok,
    input                vdtac,
    input                pq,        // 052109 PQ: tile RAM CPU slot clock
    input                tile_irqn,
    input                prot_irqn,
    output               riders_cs,

    // Object RAM containing ROM address MSB bits, used in tmnt2
    output               omsb_we,
    output      [ 8:0]   omsb_addr,
    input       [ 7:0]   omsb_dout,
    // video configuration
    output reg           objreg_cs,
    output reg           rmrd,
    output reg           dimmod,
    output reg           dimpol,
    output reg  [ 2:0]   dim,
    output reg  [ 2:0]   cbnk,      // unconnected in ssriders
    output reg           tile_bank,
    // EEPROM
    output      [ 6:0]   nv_addr,
    input       [ 7:0]   nv_dout,
    output      [ 7:0]   nv_din,
    output               nv_we,
    // Cabinet
    input         [ 6:0] joystick1, joystick2, joystick3, joystick4,
    input         [19:0] dipsw,
    input         [ 3:0] cab_1p,
    input         [ 3:0] coin,
    input         [ 3:0] service,
    input                dip_pause,
    input                dip_test,
    output        [ 7:0] st_dout,
    input         [ 7:0] debug_bus
);
`ifndef NOMAIN
wire [23:1] A, a_mx;
wire        cpu_cen, cpu_cenb, asn_mx;
wire        UDSn, LDSn, RnW, allFC, ASn, VPAn, DTACKn, BRn, BGACKn;
wire [ 2:0] FC;
reg  [ 2:0] IPLn, riders_dim;
reg         cab_cs, snd_cs, iowr_hi, iowr_lo, iowr_cs, HALTn,
            eep_di, eep_clk, eep_cs, omsb_cs, pslrm_cs, psvrm_cs,
            riders_son, riders_rmrd, adc_cs, out_cs, hit_cs, prot_cs, hip_cs;
reg  [15:0] cpu_din, cab_dout;
wire        ok_dly;
wire [15:0] glfgreat_cab, cpu_dout;
wire [ 7:0] riders_cab, lgtnfght_cab, blswhstl_cab, hip_dout;
wire [ 2:0] lgtnfght_dim;
wire        eep_rdy, eep_do, bus_cs, bus_busy, BUSn, adc;
assign      adc = 1'b0;
wire        dtac_mux, lgtnfght_son, lgtnfght_rmrd, vq_cs, bus_legit, dma_owns;
wire        vq_rnw, pq_ok;
wire [ 1:0] adc_wait;
reg         pq_l, pq_rd_ok;
reg  [ 1:0] pq_cnt;

`ifdef SIMULATION
wire [23:0] A_full = {A,1'b0};
`endif

assign a_mx     = ~tmnt_bgackn ? tmnt_addr : A;
assign main_addr= lgtnfght ? {2'd0,A[17:1]} : a_mx[19:1];
assign ram_dsn  = ~tmnt_bgackn ? tmnt_dsn : {UDSn, LDSn};
assign vq_cs    = vram_cs & (ssriders | tmnt2 | glfgreat);
assign vq_rnw   = ~tmnt_bgackn ? tmnt_wrn : RnW;
assign pq_ok    = vq_rnw ? pq_rd_ok : pq_cnt[1];
assign bus_cs   = rom_cs | vq_cs;
assign bus_busy = (rom_cs & ~ok_dly) | (vq_cs & ~pq_ok);
assign bus_legit= vq_cs;
assign adc_wait = {1'b0, glfgreat & adc_cs};
assign dma_owns = ~BGACKn;
assign BUSn     = asn_mx | &ram_dsn;

jtframe_okdly u_okdly(
    .rst    ( rst    ),
    .clk    ( clk    ),
    .cs     ( rom_cs ),
    .ok     ( rom_ok ),
    .ok_dly ( ok_dly )
);

assign cpu_we   = ~tmnt_bgackn ? ~tmnt_wrn : ~RnW;
assign omsb_we  = omsb_cs && cpu_we && !ram_dsn[0];
assign omsb_addr= { cbnk, a_mx[6:1] };
assign lmem_we  = ~ram_dsn & {2{ pslrm_cs & ~RnW}};

assign st_dout  = 0; //{ rmrd, 1'd0, prio, div8, game_id };
assign VPAn     = (lgtnfght | glfgreat) ? ~&{A[23],~ASn} : ~&{BGACKn, FC[1:0], ~ASn};
assign dtac_mux = DTACKn | ~vdtac;

always @(posedge clk) begin
    pq_l <= pq;
    if( &ram_dsn ) begin
        pq_cnt   <= 0;
        pq_rd_ok <= 0;
    end else begin
        pq_rd_ok <= pq_cnt[1];
        if( pq_cnt==0 ) begin
            if( pq && !pq_l && vq_cs ) pq_cnt <= 1;
        end else if( pq!=pq_l && !pq_cnt[1] ) pq_cnt <= pq_cnt + 2'd1;
    end
end
assign snd_wrn  = ~(snd_cs & ~RnW & (glfgreat ? ~UDSn : ~LDSn));

assign riders_cs= prot_cs & ssriders;
// tmnt2 sprite chip
assign tmnt_cs  = prot_cs & tmnt2;
assign asn_mx   = ~tmnt_bgackn ? tmnt_asn : ASn;
assign tmnt_dout= cpu_din;
assign bus_din  = ~tmnt_bgackn ? tmnt_din : cpu_dout;
assign BRn      = riders_brn    & tmnt_brn;
assign BGACKn   = riders_bgackn & tmnt_bgackn;
assign tmnt_dtack_n = DTACKn;

reg none_cs/*, wdog*/;
// not following the PALs as the dumps from PLD Archive are not readable
// with MAME's JEDUTIL
always @* begin
    rom_cs     = 0;
    ram_cs     = 0;
    pal_cs     = 0;
    iowr_lo    = 0;
    iowr_hi    = 0;
    iowr_cs    = 0;
    cab_cs     = 0;
    vram_cs    = 0; // tilesys_cs
    omsb_cs    = 0;
    obj_cs     = 0;
    objreg_cs  = 0;
    snd_cs     = 0;
    riders_son = 0;
    pcu_cs     = 0;
    prot_cs    = 0;
    // 053936
    pslrm_cs   = 0;
    psreg_cs   = 0;
    psvrm_cs   = 0;
    // glfgreat
    adc_cs     = 0;
    out_cs     = 0;
    hit_cs     = 0;
    hip_cs     = 0;
    // wdog     = 0;
    if(!asn_mx) begin if(lgtnfght) casez(A[20:16])
        5'o0?: rom_cs = 1;
        5'o10: pal_cs = 1;      // 0x08'0000
        5'o11: ram_cs = ~BUSn;  // 0x09'0000
        5'o12: case(a_mx[5:3])     // 0x0A'0000
            0,1,2: cab_cs = 1;  // 0x0A'0000~B
            3: iowr_cs = 1;     // 0x0A'0018
            4: snd_cs  = 1;
            // 5: wdog_cs = 1;
            default:;
        endcase
        5'o13: obj_cs = 1;      // 0x0B'0000
        5'o14: objreg_cs = 1;   // 0x0C'0000
        // 5'o15: bw_cs = 1; ???
        5'o16: pcu_cs  = 1;     // 0x0E'0000
        5'o20: vram_cs = 1;     // 0x10'0000
        default:;
    endcase else if(glfgreat) begin if(!A[23]) casez(A[21:12]) // 2-4-4
       //   22 1111 1111
       //   10 9876 5432
        10'b00_????_????: rom_cs  = 1;     // 00'0000 ~ 0F'FFFF - LS139 @ 3F
        10'b01_??00_00??: ram_cs  = ~BUSn; // 10'0000 ~ 10'3FFF - LS138 @ 4F
        10'b01_??00_01??: obj_cs  = 1;     // 10'4000 ~ 10'7FFF
        10'b01_??00_10??: pal_cs  = 1;     // 10'8000 ~ 10'8FFF
        10'b01_??00_11??: pslrm_cs= 1;     // 10'C000 ~ 10'CFFF 053936 line RAM
        10'b01_??01_00??: objreg_cs=1;     // 11'0000 ~ 11'0FFF OBJSET1 - 053245
        10'b01_??01_01??: objreg_cs=1;     // 11'4000 ~ 11'4FFF OBJSET2 - 053244
        10'b01_??01_10??: psreg_cs= 1;     // 11'8000 ~ 11'8FFF 053936 regs
        10'b01_??01_11??: pcu_cs  = 1;     // 11'C000 ~ 11'CFFF
        10'b01_??1?_?000: cab_cs  = 1;     // 12'0000           - LS138 @ 7E
        10'b01_??1?_?001: hit_cs  = 1;     // 12'1000           - LS138 @ 7E
        10'b01_??1?_?010: out_cs  = 1;     // 12'2000           - LS138 @ 7E
        10'b01_??1?_?011: adc_cs  = 1;     // 12'3000           - LS138 @ 7E
        10'b01_??1?_?101: snd_cs  = 1;     // 12'5000           - LS138 @ 7E

        10'b10_????_????: vram_cs = 1;     // 20'0000 ~ 2F'FFFF - LS139 @ 3F
        10'b11_????_????: psvrm_cs= 1;     // 30'0000 ~ 3F'FFFF - LS139 @ 3F
        default:;
    endcase end else if(blswhstl) case(a_mx[23:20])
        0: rom_cs    = 1;
        1: vram_cs   = 1;
        2: ram_cs    = a_mx[14] & ~BUSn;
        3: obj_cs    = 1;
        4: pal_cs    = 1;
        5: hip_cs    = 1;
        6: objreg_cs = 1;
        7: if(!a_mx[19]) case(a_mx[11:8])
                0: cab_cs  = 1;
                2: iowr_lo = 1;
                3: iowr_hi = 1;
                default:;
            endcase else case(a_mx[11:8])
                6: begin
                    snd_cs     = !a_mx[2];
                    riders_son =  a_mx[2];
                end
                7: pcu_cs = 1;
                default:;
            endcase
        default:;
    endcase else case(a_mx[23:20]) // tmnt2/ssriders
        0: rom_cs = 1;
        1: case(a_mx[19:18])
            0: ram_cs  = a_mx[14] & ~BUSn;
            1: pal_cs  = 1;  // 14'xxxx
            2: obj_cs  = 1;  // 18'xxxx (not all A bits go to OBJ chip 053245)
            3: case(a_mx[11:8]) // decoder 13G (pdf page 16)
              0,1: cab_cs  = 1;
                2: iowr_lo = 1; // EEPROM
                3: iowr_hi = 1;
                // 4: wdog    = 1;
                5: omsb_cs = 1;
                8: prot_cs = 1;
                default:;
            endcase
            default:;
        endcase
        5: case(a_mx[19:16])
            4'ha: objreg_cs = 1;
            4'hc: case(a_mx[11:8]) // 13G
                6: begin
                    snd_cs     = !a_mx[2]; // 053260
                    riders_son =  a_mx[2];
                end
                7: pcu_cs = 1;      // 053251
                default:;
                endcase
            default:;
            endcase
        6: vram_cs = 1; // probably different at boot time
        default:;
    endcase end
`ifdef SIMULATION
    none_cs = ~BUSn & ~|{rom_cs, ram_cs, pal_cs, iowr_lo, iowr_hi, iowr_cs, /*wdog,*/
        cab_cs, vram_cs, obj_cs, objreg_cs, snd_cs, riders_son, pcu_cs, prot_cs, hip_cs};
`endif
end

always @(posedge clk) begin
    IPLn    <= {tile_irqn,1'b1, blswhstl | ((lgtnfght | glfgreat) ? tile_irqn : prot_irqn)};
    HALTn   <= dip_pause & ~rst;
    cab_dout<= glfgreat ? glfgreat_cab:
               lgtnfght ? {8'd0,lgtnfght_cab}:
               blswhstl ? {8'd0,blswhstl_cab}:
                          {8'd0,riders_cab  };
    sndon   <= lgtnfght ? lgtnfght_son  : riders_son;
    dim     <= lgtnfght ? lgtnfght_dim  : riders_dim;
    rmrd    <= lgtnfght ? lgtnfght_rmrd : riders_rmrd;
    cpu_din <= rom_cs   ? rom_data         :
               ram_cs   ? ram_dout         :
               obj_cs   ? oram_dout        :
               objreg_cs? oram_dout        :
               prot_cs  ? prot_dout        :
               vram_cs  ? {2{vram_dout}}   :
               hit_cs   ? {8'd0,platch }   :
               hip_cs   ? {8'd0,hip_dout}  :
               pal_cs   ? pal_dout         :
               pslrm_cs ? lmem_dout        :
               snd_cs   ? {2{snd2main}}    : // glfgreat uses upper byte, others use the lower one
               omsb_cs  ? {8'd0,omsb_dout} :
               cab_cs   ? cab_dout         : 16'h0;
    if(out_cs) begin // glfgreat
        rmrd      <= cpu_dout[4];
        psac_bank <= cpu_dout[5];
    end
end

jtriders_cab u_riders_cab(
    .clk        ( clk           ),
    .cpu_cen    ( cpu_cen       ),
    .cs         ( cab_cs        ),
    .addr       ( a_mx[8:1]     ),
    .IPLn       ( IPLn          ),
    .LVBL       ( LVBL          ),
    .eep_do     ( eep_do        ),
    .eep_rdy    ( eep_rdy       ),
    .joystick1  ( joystick1     ),
    .joystick2  ( joystick2     ),
    .joystick3  ( joystick3     ),
    .joystick4  ( joystick4     ),
    .cab_1p     ( cab_1p        ),
    .coin       ( coin          ),
    .service    ( service       ),
    .dip_test   ( dip_test      ),
    .dout       ( riders_cab    )
);

jtglfgreat_cab u_cab(
    .clk        ( clk           ),
    .cpu_cen    ( cpu_cen       ),
    .cs         ( cab_cs        ),
    .dma        ( dma_bsy       ),
    .dipsw      ( dipsw         ),
    .joystick1  ( joystick1     ),
    .joystick2  ( joystick2     ),
    .joystick3  ( joystick3     ),
    .joystick4  ( joystick4     ),
    .addr       ( A[8:1]        ),
    .cab_1p     ( cab_1p        ),
    .coin       ( coin          ),
    .service    ( service[0]    ),
    .dip_test   ( dip_test      ),
    .adc        ( adc           ),
    .dout       ( glfgreat_cab  )
);

jtlgtnfght_cab u_lgtnfght_cab(
    .clk        ( clk           ),
    .cpu_n      ( cpu_n         ),       // low when CPU can access video RAM
    .addr       ( A[4:1]        ),
    .joystick1  ( joystick1     ),
    .joystick2  ( joystick2     ),
    .dipsw      ( dipsw         ),
    .cab_1p     ( cab_1p[1:0]   ),
    .coin       ( coin[1:0]     ),
    .service    ( service[0]    ),
    .dip_test   ( dip_test      ),
    .dout       ( lgtnfght_cab  )
);

jtblswhstl_cab u_blswhstl_cab(
    .clk        ( clk           ),
    .addr       ( a_mx[2:1]     ),
    .eep_rdy    ( eep_rdy       ),
    .eep_do     ( eep_do        ),
    .dma        ( dma_bsy       ),
    .joystick1  ( joystick1     ),
    .joystick2  ( joystick2     ),
    .cab_1p     ( cab_1p[1:0]   ),
    .coin       ( coin[1:0]     ),
    .service    ( service[0]    ),
    .dip_test   ( dip_test      ),
    .dout       ( blswhstl_cab  )
);

jtk054000 u_hip(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .cs         ( hip_cs        ),
    .addr       ( a_mx[5:1]     ),
    .we         ( cpu_we        ),
    .din        ( cpu_dout[7:0] ),
    .dout       ( hip_dout      )
);

jtlgtnfght_com u_lgtnfght_com(
    .clk        ( clk           ),
    .din        ( cpu_dout      ),
    .dsn        ( {UDSn,LDSn}   ),
    .rnw        ( RnW           ),
    .cs         ( iowr_cs       ),
    .cl         ( lgtnfght_dim  ),
    .sndon      ( lgtnfght_son  ),
    .vromrd     ( lgtnfght_rmrd )
);

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        riders_dim  <= 0;
        riders_rmrd <= 0;
        dimpol  <= 0;
        dimmod  <= 0;
        eep_di  <= 0;
        eep_cs  <= 0;
        eep_clk <= 0;
        cbnk    <= 0;
        tile_bank <= 0;
    end else begin
        if( iowr_lo  ) { cbnk, dimpol, dimmod, eep_clk, eep_cs, eep_di } <= cpu_dout[7:0];
        if( iowr_hi  ) { tile_bank, riders_dim, riders_rmrd } <= cpu_dout[7:3];
    end
end

jt5911 #(.SIMFILE("nvram.bin")) u_eeprom(
    .rst        ( rst       ),
    .clk        ( clk       ),
    // chip interface
    .sclk       ( eep_clk   ),         // serial clock
    .sdi        ( eep_di    ),         // serial data in
    .sdo        ( eep_do    ),         // serial data out
    .rdy        ( eep_rdy   ),
    .scs        ( eep_cs    ),         // chip select, active high. Goes low in between instructions
    // Dump access
    .mem_addr   ( nv_addr   ),
    .mem_din    ( nv_din    ),
    .mem_we     ( nv_we     ),
    .mem_dout   ( nv_dout   ),
    // NVRAM contents changed
    .dump_clr   ( 1'b0      ),
    .dump_flag  (           )
);

// The board seems to control DTACKn with combinational logic
// DTACKn follows ASn with a delay of ~15.6ns
jtframe_68kdtack_cen #(.W(6),.RECOVERY(1)) u_dtack(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cpu_cen    ( cpu_cen   ),
    .cpu_cenb   ( cpu_cenb  ),
    .bus_cs     ( bus_cs    ),
    .bus_busy   ( bus_busy  ),
    .bus_legit  ( bus_legit ),
    .bus_ack    ( dma_owns  ),
    .RnW        ( RnW       ),
    .BGACKn     ( 1'b1      ),
    .ASn        ( asn_mx    ),
    .DSn        ( ram_dsn   ),
    .num        ( 5'd1      ),  // numerator
    .den        ( 6'd3      ),  // denominator, 3 (16MHz)
    .DTACKn     ( DTACKn    ),
    .waitn      ( adc_wait  ),
    // Frequency report
    .fave       (           ),
    .fworst     (           )
);

jtframe_m68k u_cpu(
    .clk        ( clk         ),
    .rst        ( rst         ),
    .RESETn     (             ),
    .cpu_cen    ( cpu_cen     ),
    .cpu_cenb   ( cpu_cenb    ),

    // Buses
    .eab        ( A           ),
    .iEdb       ( cpu_din     ),
    .oEdb       ( cpu_dout    ),


    .eRWn       ( RnW         ),
    .LDSn       ( LDSn        ),
    .UDSn       ( UDSn        ),
    .ASn        ( ASn         ),
    .VPAn       ( VPAn        ),
    .FC         ( FC          ),

    .BERRn      ( 1'b1        ),
    // Bus arbitrion
    .HALTn      ( HALTn       ),
    .BRn        ( BRn         ),
    .BGACKn     ( BGACKn      ),
    .BGn        ( BGn         ),

    .DTACKn     ( dtac_mux    ),
    .IPLn       ( IPLn        ) // VBLANK
);
`else
    reg [7:0] saved[0:0];
    integer f,fcnt=0;

    initial begin
        f=$fopen("other.bin","rb");
        if( f!=0 ) begin
            fcnt=$fread(saved,f);
            $fclose(f);
            $display("Read %1d bytes for dimming configuration", fcnt);
            {dimpol,dimmod,dim} = {saved[0][5:4],saved[0][2:0]};
            tile_bank = saved[0][7];
        end else begin
            {dimpol,dimmod,dim} = 0;
            tile_bank = 0;
        end
    end
    initial begin
        cbnk      = 0;
        obj_cs    = 0;
        objreg_cs = 0;
        pal_cs    = 0;
        pcu_cs    = 0;
        ram_cs    = 0;
        rmrd      = 0;
        rom_cs    = 0;
        sndon     = 0;
        vram_cs   = 0;
        riders_cs = 0;
        tmnt_cs   = 0;
        psreg_cs  = 0;
        psac_bank = 0;
    end
    assign
        bus_din   = 0,
        cpu_we    = 0,
        main_addr = 0,
        ram_dsn   = 0,
        lmem_we   = 0,
        snd_wrn   = 0,
        st_dout   = 0,
        nv_addr   = 0,
        nv_din    = 0,
        omsb_addr = 0,
        omsb_we   = 0,
        BGn       = 0,
        nv_we     = 0,
        tmnt_dout = 0,
        tmnt_dtack_n = 1;
`endif
endmodule
