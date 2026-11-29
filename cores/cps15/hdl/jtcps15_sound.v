/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-9-2020 */

module jtcps15_sound(
`ifdef CPS15_SAVESTATE
    input             ss_park, ss_resume, ss_hold, ss_replay,
    output            ss_entered, ss_parked, ss_replay_done,
    input             ss_req, ss_wr,
    input      [13:0] ss_addr,
    input      [15:0] ss_din,
    output reg [15:0] ss_dout,

    input             ss_hold96, ss_dsp_req, ss_dsp_wr,
    input      [11:0] ss_dsp_addr,
    output     [15:0] ss_dsp_dout,
`endif
    input             rst,
    input             clk96,
    input             clk48,
    input             cen8,
    input             vol_up,
    input             vol_down,
    output reg [12:0] volume, // volume moves in 2dB steps
    // Decode keys
    input             kabuki_we,
    input             kabuki_en,

    // Interface with main CPU
    input      [23:1] main_addr,
    input      [ 7:0] main_dout,
    output reg [ 7:0] main_din,
    input             main_ldswn,
    input             main_buse_n,
    output            main_busakn,
    output            main_waitn,

    // ROM
    output reg [18:0] rom_addr, // 512 kByte
    output reg        rom_cs,
    input      [ 7:0] rom_data,
    input             rom_ok,

    // QSound sample ROM
    output reg [22:0] qsnd_addr, // max 8 MB.
    output            qsnd_cs,
    input      [ 7:0] qsnd_data,
    input             qsnd_ok,

    // ROM programming interface
    input      [12:0] prog_addr,
    input      [ 7:0] prog_data,
    input             prog_we,

    // Sound output
    output reg signed [15:0] qsnd_l,
    output reg signed [15:0] qsnd_r
);

`ifndef NOSOUND

localparam LATCH=`ifdef KABUKI_LATCH 1 `else 0 `endif ;

wire        cpu_cen, cen_extra;
wire [ 7:0] dec_dout, ram_dout, cpu_dout, bus_din;
wire [15:0] A, bus_A;
reg  [ 3:0] bank;
reg  [ 7:0] cpu_din;
reg         rstn;
reg         ram_cs, bank_cs, qsnd_wr, qsnd_rd;
wire        ram_we, int_n, mreq_n, wr_n, rd_n, m1_n, iorq_n;
wire        busrq_n, busak_n, halt_n, z80_buswn;
wire        bus_wrn, bus_mreqn, main_busn;
reg         main_busn_dly;

`ifdef CPS15_SAVESTATE
wire        ss_ram = ss_req && !ss_addr[13];
wire        ss_regs = ss_req && ss_addr[13:4]==10'h200;
wire        ss_regs_wr = ss_regs && ss_wr;
wire [ 7:0] monitor_data;
wire        monitor_nmi, monitor_hit;
wire [15:0] monitor_state, ss_timer, ss_dsp_core, ss_resampler;

assign ss_replay_done = ss_replay; // The DSP resumes directly from restored state.

jtcps1_ss_z80 u_monitor(
    .clk(clk48), .cen(cpu_cen), .reset_n(rstn),
    .park_req(ss_park), .entered(ss_entered), .parked(ss_parked), .resume(ss_resume),
    .a(A), .m1_n(m1_n), .mreq_n(mreq_n), .iorq_n(iorq_n), .rd_n(rd_n), .wr_n(wr_n),
    .wait_n(main_busn && (!rom_cs || op_ok)), .dout(cpu_dout), .din_bus(cpu_din),
    .nmi_park(monitor_nmi), .sel_mon(monitor_hit), .mon_data(monitor_data),
    .ss_sel(ss_addr[0]), .ss_wr(ss_regs_wr && ss_addr[3:1]==0),
    .ss_wdata(ss_din), .ss_rdata(monitor_state)
);
`endif

// QSound registers
reg         [23:0] cpu2dsp;
reg                dsp_irq; // UR6B in schematics
reg         [ 1:0] dsp_datasel;
reg  signed [15:0] reg_left, reg_right, pre_l, pre_r;
wire signed [15:0] left, right;

// DSP16 wires
wire [15:0] dsp_ab, dsp_pbus_out;
reg  [15:0] dsp_pbus_in;
wire        dsp_pods_n, dsp_pids_n;
wire        dsp_do, dsp_ock, dsp_doen;
wire        dsp_iack, dsp_ext_rq;
reg         dsp_rst;
wire        dsp_psel, dsp_sadd, dsp_rdy_n;
wire        dsp_cen_cko;
wire        cen_dsp;
reg         base_sample;

reg         last_pids_n;
reg         rom_okl, last_romcs;

assign      dsp_rdy_n = ~(dsp_irq | dsp_iack);
assign      dsp_doen  = 1; // ignored by dsp16

jtcps15_qsnd_cen u_dspcen(
`ifdef CPS15_SAVESTATE
    .ss_hold96   ( ss_hold96     ),
    .ss_wr       ( ss_dsp_req && ss_dsp_wr && ss_dsp_addr[11:3]==9'h111 ),
    .ss_addr     ( ss_dsp_addr[2:0] ),
    .ss_din      ( ss_din        ),
    .ss_dout     ( ss_resampler  ),
`endif
    .clk96       ( clk96       ),
    .clk48       ( clk48       ),
    .rst         ( rst         ),
    .base_sample ( base_sample ),
    .qsnd_ok     ( qsnd_ok     ),
    .ext_rq      ( dsp_ext_rq  ),
    .qsnd_cen    ( cen_dsp     ),
    // sound resample
    .l_in        ( pre_l       ),
    .r_in        ( pre_r       ),
    .l_out       ( left        ),
    .r_out       ( right       )
);

// the DSP output only changes every 4000 clk96 cycles; jtframe_rcmix runs on clk48
always @(posedge clk48) begin
    qsnd_l <= left;
    qsnd_r <= right;
end

`ifdef SIMULATION
wire bank_access = rom_cs & A[15];
`endif

reg [1:0] ram_ok;
reg  main_busnl;
wire bus_equ, op_ok;

assign bus_equ     = main_busn == main_busnl;
assign ram_we      = ram_cs && !bus_wrn;
assign bus_A       = main_busn ?        A : main_addr[16:1];
assign bus_wrn     = main_busn ?     wr_n : main_ldswn;
assign bus_din     = main_busn ? cpu_dout : main_dout;
assign bus_mreqn   = main_busn ?   mreq_n : main_buse_n;
assign main_busakn = main_busn_dly | main_busn | busrq_n |
    //(rom_cs & ~(rom_ok & rom_okl)) |
    (rom_cs & ~last_romcs);
assign main_waitn  = rom_cs ? rom_ok & rom_okl : bus_equ & ram_ok[0];
assign op_ok       = (LATCH==0 || A[15]) ? rom_ok : rom_okl & rom_ok;

always @(posedge clk48) begin
    main_busnl <= main_busn;
    ram_ok <= { ram_ok[0] & bus_equ, bus_equ };
    if(!main_busn) main_din <= cpu_din; // bus output
    main_busn_dly <= main_busn;
    rom_okl    <= rom_ok;
    last_romcs <= rom_cs;
end

always @(negedge clk48) begin
    rstn <= ~rst;
end

always @(*) begin
    rom_cs  = !bus_mreqn && (!bus_A[15] || bus_A[15:14]==2'b10);
    `ifdef CPS15_SAVESTATE
    if(main_busn && monitor_hit) rom_cs = 0;
    `endif
    rom_addr = (bus_A[15] ? ({ 1'b0, bank, bus_A[13:0] } + 19'h8000) : { 4'b0, bus_A[14:0] });
    ram_cs   = !bus_mreqn && (bus_A[15:12] == 4'hc || bus_A[15:12]==4'hf);
    qsnd_wr  = !bus_mreqn && !bus_wrn && (bus_A[15:12] == 4'hd && bus_A[2:0]<=3'd2);
    bank_cs  = !bus_mreqn && !bus_wrn && (bus_A[15:12] == 4'hd && bus_A[2:0]==3'd3);
    qsnd_rd  = !bus_mreqn && !rd_n && (bus_A[15:12] == 4'hd && bus_A[2:0]==3'd7);
end

wire qs1l_w = qsnd_wr && A[2:0]==2;
reg [23:0] cpu2dsp_s;

always @(posedge clk48, posedge rst) begin
    if ( rst ) begin
        bank    <= 4'd0;
        cpu2dsp <= 24'd0;
        dsp_rst <= 1;
    `ifdef CPS15_SAVESTATE
    end else if(ss_hold) begin
        if(ss_regs_wr) case(ss_addr[3:0])
            4'd2: {dsp_rst,bank} <= ss_din[4:0];
            4'd3: cpu2dsp[15:0]  <= ss_din;
            4'd4: cpu2dsp[23:16]<= ss_din[7:0];
            default: ;
        endcase
    `endif
    end else begin
        if( bank_cs ) begin
            bank    <= bus_din[3:0];
            dsp_rst <= ~bus_din[7];
        end
        if( qsnd_wr ) begin
            case( A[2:0] )
                0: cpu2dsp[15: 8] <= bus_din; // data word MSB
                1: cpu2dsp[ 7: 0] <= bus_din; // data word LSB
                2: cpu2dsp[23:16] <= bus_din; // address
                default:;
            endcase // A[2:0]
        end
    end
end

always @(*) begin
    cpu_din =  rom_cs ? ( A[15] ? rom_data : dec_dout ) : (
               ram_cs ? ram_dout : (
              qsnd_rd ? { dsp_rdy_n, 3'b111, bank } : 8'hff
              ));
end

assign busrq_n = main_buse_n;
assign main_busn = busak_n;

jtcps15_z80int u_z80int(
`ifdef CPS15_SAVESTATE
    .ss_hold( ss_hold ),
    .ss_wr  ( ss_regs_wr && ss_addr[3:0]==4'd6 ),
    .ss_din ( ss_din ),
    .ss_dout( ss_timer ),
`endif
    .clk    ( clk48     ),
    .rst    ( rst       ),
    .cen8   ( cen8      ),
    .m1_n   ( m1_n      ),
    .iorq_n ( iorq_n    ),
    .int_n  ( int_n     )
);

jtcps15_z80wait u_extrawait(
    .clk    ( clk48     ),
    .rst    ( rst       ),
    .cen8   ( cen8      ),
    .m1_n   ( m1_n      ),
    .addr   ( A[15:12]  ),
    .cen_cpu( cen_extra )
);

jtframe_ram #(.AW(13)) u_z80ram( // 8 kB!
    .clk    ( clk48         ),
    .cen    ( 1'b1          ),
`ifdef CPS15_SAVESTATE
    .data   ( ss_ram ? ss_din[7:0] : bus_din ),
    .addr   ( ss_ram ? ss_addr[12:0] : bus_A[12:0] ),
    .we     ( ss_ram ? ss_wr : ram_we && !ss_hold ),
`else
    .data   ( bus_din       ),
    .addr   ( bus_A[12:0]   ),
    .we     ( ram_we        ),
`endif
    .q      ( ram_dout      )
);

jtframe_kabuki #(LATCH) u_kabuki(
    .clk        ( clk48       ),    // Uses the clock of the header strobes
    .m1_n       ( m1_n        ),
    .mreq_n     ( mreq_n      ),
    .rd_n       ( rd_n        ),
    .addr       ( A           ),
    .din        ( rom_data    ),
    .en         ( kabuki_en   ),
    // Decode keys
    .prog_data  ( prog_data   ),
    .prog_we    ( kabuki_we   ),
    .dout       ( dec_dout    )
);

jtframe_z80_romwait u_cpu(
    .rst_n      ( rstn        ),
    .clk        ( clk48       ),
    .cen        ( cen_extra   ),
    .cpu_cen    ( cpu_cen     ),
`ifdef CPS15_SAVESTATE
    .int_n      ( int_n | ss_entered ),
    .nmi_n      ( ~monitor_nmi ),
`else
    .int_n      ( int_n       ),
    .nmi_n      ( 1'b1        ),
`endif
    .busrq_n    ( busrq_n     ),
    .m1_n       ( m1_n        ),
    .mreq_n     ( mreq_n      ),
    .iorq_n     ( iorq_n      ),
    .rd_n       ( rd_n        ),
    .wr_n       ( wr_n        ),
    .rfsh_n     (             ),
    .halt_n     ( halt_n      ),
    .busak_n    ( busak_n     ),
    .A          ( A           ),
`ifdef CPS15_SAVESTATE
    .din        ( monitor_hit && main_busn ? monitor_data : cpu_din ),
`else
    .din        ( cpu_din     ),
`endif
    .dout       ( cpu_dout    ),
    // manage access to ROM data from SDRAM
    .rom_cs     ( rom_cs      ),
    .rom_ok     ( op_ok       )
);

reg last_vol_up, last_vol_down;
reg last_sadd, last_pods_n;
reg audio_ws;
reg dsp_dsel96;

// DSP16 glue logic
always @(posedge clk48, posedge rst) begin
    if ( rst ) begin
        dsp_irq    <= 0;
        dsp_datasel<= 2'd0;
    `ifdef CPS15_SAVESTATE
    end else if(ss_hold) begin
        if(ss_regs_wr && ss_addr[3:0]==4'd5)
            {last_pids_n,dsp_irq,dsp_datasel} <= ss_din[3:0];
    `endif
    end else begin
        last_pids_n <= dsp_pids_n;
        if( qs1l_w ) begin
            dsp_irq <= 1; // read MSB
            dsp_datasel <= 2'b11;
        end else begin
            if( dsp_pids_n && !last_pids_n ) begin
                dsp_irq <= 0; // read LSB
                dsp_datasel <= dsp_datasel>>1;
            end
        end
    end
end

reg [12:0] vol_lut[0:39];
reg [ 5:0] vol_st;

initial begin
    vol_lut[ 0]=13'h1010; vol_lut[ 1]=13'h1008; vol_lut[ 2]=13'h1004; vol_lut[ 3]=13'h1002;
    vol_lut[ 4]=13'h1001; vol_lut[ 5]=13'h0810; vol_lut[ 6]=13'h0808; vol_lut[ 7]=13'h0804;
    vol_lut[ 8]=13'h0802; vol_lut[ 9]=13'h0801; vol_lut[10]=13'h0410; vol_lut[11]=13'h0408;
    vol_lut[12]=13'h0404; vol_lut[13]=13'h0402; vol_lut[14]=13'h0401; vol_lut[15]=13'h0210;
    vol_lut[16]=13'h0208; vol_lut[17]=13'h0204; vol_lut[18]=13'h0202; vol_lut[19]=13'h0201;
    vol_lut[20]=13'h0110; vol_lut[21]=13'h0108; vol_lut[22]=13'h0104; vol_lut[23]=13'h0102;
    vol_lut[24]=13'h0101; vol_lut[25]=13'h0090; vol_lut[26]=13'h0088; vol_lut[27]=13'h0084;
    vol_lut[28]=13'h0082; vol_lut[29]=13'h0081; vol_lut[30]=13'h0050; vol_lut[31]=13'h0048;
    vol_lut[32]=13'h0044; vol_lut[33]=13'h0042; vol_lut[34]=13'h0041; vol_lut[35]=13'h0030;
    vol_lut[36]=13'h0028; vol_lut[37]=13'h0024; vol_lut[38]=13'h0022; vol_lut[39]=13'h0021;
end

// volume control
always @(posedge clk48, posedge rst) begin
    if ( rst ) begin
        volume     <= 13'b0;   // I think the volume is never actually read by the DSP
        vol_st     <= 6'd39;   // Max
    end else begin
        last_vol_up   <= vol_up;
        last_vol_down <= vol_down;
        if( vol_up && !last_vol_up ) begin
            if( vol_st < 6'd39 ) vol_st <= vol_st+6'd1;
        end else if( vol_down && !last_vol_down ) begin
            if( vol_st != 6'd0 ) vol_st <= vol_st-6'd1;
        end
        volume <= vol_lut[vol_st];
    end
end

reg [15:0] ser_cnt;
reg        dsp_ockl;
reg        left_done, right_done;

`ifdef CPS15_SAVESTATE
reg [15:0] ss_audio_glue;
wire ss_glue_wr = ss_dsp_req && ss_dsp_wr && ss_dsp_addr[11:3]==9'h110;

always @(*) begin
    case(ss_addr[3:0])
        4'd0, 4'd1: ss_dout = monitor_state;
        4'd2: ss_dout = {11'd0,dsp_rst,bank};
        4'd3: ss_dout = cpu2dsp[15:0];
        4'd4: ss_dout = {8'd0,cpu2dsp[23:16]};
        4'd5: ss_dout = {12'd0,last_pids_n,dsp_irq,dsp_datasel};
        4'd6: ss_dout = ss_timer;
        default: ss_dout = 0;
    endcase
    if(ss_ram) ss_dout = {8'd0,ram_dout};
end

always @(*) begin
    case(ss_dsp_addr[2:0])
        3'd0: ss_audio_glue = qsnd_addr[15:0];
        3'd1: ss_audio_glue = {1'b0,last_sadd,last_pods_n,dsp_ockl,audio_ws,dsp_dsel96,
                               left_done,right_done,base_sample,qsnd_addr[22:16]};
        3'd2: ss_audio_glue = ser_cnt;
        3'd3: ss_audio_glue = reg_left;
        3'd4: ss_audio_glue = reg_right;
        3'd5: ss_audio_glue = pre_l;
        3'd6: ss_audio_glue = pre_r;
        3'd7: ss_audio_glue = cpu2dsp_s[15:0];
    endcase
end

assign ss_dsp_dout = ss_dsp_addr[11:3]==9'h110 ? ss_audio_glue :
                     ss_dsp_addr[11:3]==9'h111 ? ss_resampler  :
                     ss_dsp_addr==12'h890     ? {8'd0,cpu2dsp_s[23:16]} : ss_dsp_core;
`endif

always @(posedge clk96, posedge rst) begin
    if ( rst ) begin
        audio_ws   <= 0;
        qsnd_addr  <= 23'd0;
        base_sample<= 0;
        dsp_dsel96 <= 0;
        pre_l      <= 16'd0;
        pre_r      <= 16'd0;
        cpu2dsp_s  <= 24'd0;
    `ifdef CPS15_SAVESTATE
    end else if(ss_hold96) begin
        if(ss_glue_wr) case(ss_dsp_addr[2:0])
            3'd0: qsnd_addr[15:0] <= ss_din;
            3'd1: {last_sadd,last_pods_n,dsp_ockl,audio_ws,dsp_dsel96,
                   left_done,right_done,base_sample,qsnd_addr[22:16]} <= ss_din[14:0];
            3'd2: ser_cnt <= ss_din;
            3'd3: reg_left <= ss_din;
            3'd4: reg_right <= ss_din;
            3'd5: pre_l <= ss_din;
            3'd6: pre_r <= ss_din;
            3'd7: cpu2dsp_s[15:0] <= ss_din;
        endcase
        if(ss_dsp_req && ss_dsp_wr && ss_dsp_addr==12'h890) cpu2dsp_s[23:16] <= ss_din[7:0];
    `endif
    end else begin
        last_pods_n <= dsp_pods_n;
        dsp_dsel96  <= dsp_datasel[1];
        dsp_ockl    <= dsp_ock;

        // latch sound data like the TDA1543 would
        last_sadd <= dsp_sadd;
        if( dsp_irq ) cpu2dsp_s <= cpu2dsp;
        if( !dsp_sadd && last_sadd ) begin
            audio_ws <= dsp_psel;
            ser_cnt  <= 16'hffff;
        end
        if( dsp_ockl & ~dsp_ock & ser_cnt[15] ) begin
            ser_cnt <= ser_cnt << 1;
            if( audio_ws ) begin
                reg_right <= { reg_right[14:0], dsp_do };
                if( !ser_cnt[14] ) right_done <= 1;
            end else begin
                reg_left <= { reg_left[14:0], dsp_do };
                if( !ser_cnt[14] ) left_done <= 1;
            end
        end
        if( left_done & right_done ) begin
            pre_l <= reg_left;
            pre_r <= reg_right;
            base_sample <= 1;
            left_done  <= 0;
            right_done <= 0;
        end else begin
            base_sample <= 0;
        end
        // latch QSound ROM address
        if( dsp_pods_n && !last_pods_n) begin
            qsnd_addr[15:0] <= dsp_pbus_out;
        end
        if( dsp_ab[15] && dsp_cen_cko ) begin
            qsnd_addr[22:16] <= dsp_ab[6:0];
        end
    end
end

always @(*) begin
    dsp_pbus_in = dsp_dsel96 ? {8'd0, cpu2dsp_s[23:16]} : cpu2dsp_s[15:0];
end

wire        dsp_fault;

assign qsnd_cs = 1;

jtdsp16 u_dsp16(
`ifdef CPS15_SAVESTATE
    .ss_hold    ( ss_hold96     ),
    .ss_req     ( ss_dsp_req && ss_dsp_addr<12'h880 ),
    .ss_wr      ( ss_dsp_wr     ),
    .ss_addr    ( ss_dsp_addr   ),
    .ss_din     ( ss_din        ),
    .ss_dout    ( ss_dsp_core   ),
`endif
    .rst        ( dsp_rst       ),
    .clk        ( clk96         ),
    .clk_en     ( cen_dsp       ),

    .cen_cko    ( dsp_cen_cko   ),
    .ab         ( dsp_ab        ),  // address bus
    .rb_din     ( { qsnd_data, 8'h0 } ),  // ROM data bus
    .ext_rq     ( dsp_ext_rq    ),
    .ext_ok     ( qsnd_ok       ),
    // Parallel I/O
    .pbus_in    ( dsp_pbus_in   ),
    .pbus_out   ( dsp_pbus_out  ),
    .pods_n     ( dsp_pods_n    ),  // parallel output data strobe
    .pids_n     ( dsp_pids_n    ),  // parallel input  data strobe
    // Serial output
    .sdo        ( dsp_do        ),  // serial data output
    .ock        ( dsp_ock       ),  // output clock
    .doen       ( dsp_doen      ),  // data output enable
    .sadd       ( dsp_sadd      ),  // serial address
    .psel       ( dsp_psel      ),  // peripheral select
    .ser_out    (               ),  // debug output to bypass the serial register
    // Unused by QSound firmware:
    .ose        (               ),  // output shift register empty
    .old        (               ),  // output load
    .ibf        (               ),  // input buffer full
    .di         (               ),  // serial data input
    .ick        (               ),  // serial data input clock
    .ild        (               ),  // serial data input load
    // interrupts
    .irq        ( dsp_irq       ),  // interrupt
    .iack       ( dsp_iack      ),  // interrupt acknowledgement
    // ROM programming interface
    .prog_addr  ( prog_addr     ),
    .prog_data  ( prog_data     ),
    .prog_we    ( prog_we       ),
    // Debug
    .fault      ( dsp_fault     )
);
`else
`ifdef CPS15_SAVESTATE
assign ss_entered = 0;
assign ss_parked = 1;
assign ss_replay_done = ss_replay;
assign ss_dsp_dout = 0;
always @(*) ss_dout = 0;
`endif
assign main_busakn = 1'b1;
assign main_waitn  = 1'b1;
assign qsnd_cs     = 1'b0;
initial begin
    qsnd_l = 16'sd0;
    qsnd_r = 16'sd0;
end

initial begin
    volume     = 13'd0;
    main_din   = 8'hff;
    rom_addr   = 19'd0;
    rom_cs     = 1'b0;
    qsnd_addr  = 23'd0;
end
`endif

endmodule

//////////////////////////// Small modules only instantiated by jtcps15_sound

module jtcps15_z80int(
`ifdef CPS15_SAVESTATE
    input             ss_hold, ss_wr,
    input      [15:0] ss_din,
    output     [15:0] ss_dout,
`endif
    input      clk,
    input      rst,
    input      cen8,
    input      m1_n,
    input      iorq_n,
    output reg int_n
);

reg  [14:0] cnt;
wire        cntover = cnt==15'd31999;
`ifdef CPS15_SAVESTATE
assign ss_dout = {int_n,cnt};
`endif

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        cnt   <= 15'd0;
        int_n <= 1;
    `ifdef CPS15_SAVESTATE
    end else if(ss_hold) begin
        if(ss_wr) {int_n,cnt} <= ss_din;
    `endif
    end else if(cen8) begin
        cnt <= cntover ? 15'd0 : (cnt+15'd1);
        if( !m1_n && !iorq_n )
            int_n <= 1;
        else
            if( cntover ) int_n <= 0;

    end
end

endmodule

// There is an extra cycle for
// -OP access above C000
// -All data access
// This could be to give extra time to Kabuki decode logic

module jtcps15_z80wait(
    input         clk,
    input         rst,
    input         cen8,
    input         m1_n,
    input [15:12] addr,
    output        cen_cpu
);

assign cen_cpu = cen8;

// It slows down music, I think this isn't correct
// I have to check the PAL output with Loic.
/*
reg idle;

assign cen_cpu = cen8 & ~idle;

always @(posedge clk, posedge rst) begin
    if( rst )
        idle <= 0;
    else if(cen8) begin
        if( (addr[15:14]==2'b11 || m1_n) && !idle )
            idle <= 1;
        else
            idle <= 0;
    end
end
*/
endmodule

// M68000 requests and gets the bus in a synchronous way

module jtcps15_z80buslock(
    input         clk,
    input         rst,
    input         cen8,
    output  reg   busrq_n,  // to Z80
    input         busak_n,  // from Z80
    // Signals from M68000
    input         buse_n,   // request from M68000
    input [23:12] m68_addr,
    input         m68_buswen,
    output        z80_buswn,
    output  reg   m68_busakn    // to M68
);

parameter CPS2=0;

wire shared_addr = CPS2 ? m68_addr[23:16]==8'h61 : (
                   (m68_addr[23:12]>=12'hf18 && m68_addr[23:12]<12'hf1a ) ||
                   (m68_addr[23:12]>=12'hf1e && m68_addr[23:12]<12'hf20 ) );

assign z80_buswn = m68_buswen | m68_busakn;

reg last_busen, last_busakn;
reg preqrqn;

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        m68_busakn <= 1'b1;
        busrq_n    <= 1'b1;
        preqrqn    <= 1'b1;
    end else if(cen8) begin
        // to Z80
        last_busen <= buse_n;
        if( !buse_n && last_busen)
            preqrqn <= 1'b0;
        else if( buse_n ) begin
            preqrqn <= 1'b1;
            busrq_n <= 1;
        end
        if( !preqrqn && busak_n ) busrq_n <= 0;

        // to M68
        last_busakn <= busak_n;
        m68_busakn  <= busak_n | last_busakn | buse_n;
    end
end

endmodule

module jtcps15_qsnd_cen(
`ifdef CPS15_SAVESTATE
    input              ss_hold96, ss_wr,
    input        [2:0] ss_addr,
    input       [15:0] ss_din,
    output reg  [15:0] ss_dout,
`endif
    input       clk96,
    input       clk48,
    input       rst,
    input       base_sample,
    input       qsnd_ok,
    input       ext_rq,
    // resample
    input signed [15:0] l_in,
    input signed [15:0] r_in,
    output reg signed [15:0] l_out,
    output reg signed [15:0] r_out,
    // clock enable
    output reg  qsnd_cen
);

wire [13:0] MAXCNT = 14'd3999;

reg [13:0] cnt;
reg        sleep;

`ifdef CPS15_SAVESTATE
always @(*) begin
    case(ss_addr)
        3'd0: ss_dout = {sleep,qsnd_cen,cnt};
        3'd2: ss_dout = l_out;
        3'd3: ss_dout = r_out;
        default: ss_dout = 0;
    endcase
end
`endif

always @(posedge clk96, posedge rst) begin
    if( rst ) begin
        cnt      <= 14'd0;
        sleep    <= 0;
        qsnd_cen <= 1;
        l_out    <= 16'd0;
        r_out    <= 16'd0;
    `ifdef CPS15_SAVESTATE
    end else if(ss_hold96) begin
        if(ss_wr) case(ss_addr)
            3'd0: {sleep,qsnd_cen,cnt} <= ss_din;
            3'd2: l_out <= ss_din;
            3'd3: r_out <= ss_din;
            default: ;
        endcase
    `endif
    end else begin
        qsnd_cen <= ~sleep & qsnd_ok;
        if( cnt == MAXCNT ) begin
            sleep    <= 0;
            cnt      <= 14'd0;
            l_out    <= l_in;
            r_out    <= r_in;
        end else begin
            cnt      <= cnt + 14'd1;
            if( base_sample ) sleep <= 1;
        end
    end
end

endmodule
