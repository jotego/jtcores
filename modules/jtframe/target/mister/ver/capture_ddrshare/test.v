`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam HW=9, VW=8;
localparam LINE=3196, HBLANK=640, GUARD=128;
localparam [28:0] SLOT=29'h07FC_0000;

reg clk=0, rst=1, game_rst=0;
always #10 clk = ~clk;

integer   hcyc=0, vline=0;
reg       lhbl=0, vs=0, frame=0, pxl_cen=0;
reg [2:0] cendiv=0;

always @(posedge clk) begin
    cendiv  <= cendiv==7 ? 3'd0 : cendiv+3'd1;
    pxl_cen <= cendiv==7;
    if( pxl_cen ) begin
        hcyc <= hcyc>=LINE/8-1 ? 0 : hcyc+1;
        if( hcyc>=LINE/8-1 ) vline <= vline+1;
        lhbl <= hcyc >= HBLANK/8;
    end
end

reg            ln_done=0, wr_seen=0;
reg  [VW-1:0]  ln_v=0;
wire [HW-1:0]  fb_addr, rd_addr;
wire           fb_clr, fb_done, line, scr_we;
wire [  15:0]  fb_dout;
reg  [  15:0]  fb_din;
wire [   7:0]  g_burstcnt, g_be;
wire [  28:0]  g_addr;
wire           g_rd, g_we, g_busy;
wire [  63:0]  g_din;
reg  [  63:0]  ddr_dout=0;
reg            ddr_ready=0, ddr_busy=0;
integer        gap=0;
reg            vary=0;

always @(posedge clk) fb_din <= { 1'b1, ln_v[5:0], fb_addr };

always @(posedge clk) begin
    if( rst || game_rst ) begin
        ln_done <= 0;
        gap     <= 20;
        ln_v    <= 0;
    end else begin
        if( fb_done ) begin
            ln_done <= 0;
            gap     <= 20+(vary ? $urandom%800 : 0);
            ln_v    <= ln_v+1'd1;
        end else if( gap!=0 ) begin
            gap <= gap-1;
        end else begin
            ln_done <= 1;
        end
    end
end

wire [VW-1:0] vrender = ln_v-8'd2;

jtframe_lfbuf_ddr_ctrl #(.HW(HW),.VW(VW)) u_game(
    .rst            ( rst | game_rst ),
    .clk            ( clk            ),
    .steady         ( 1'b0 ),
    .pxl_cen        ( pxl_cen        ),
    .lhbl           ( lhbl           ),
    .ln_done        ( ln_done        ),
    .fb_keep        ( 1'b1           ),
    .vrender        ( vrender        ),
    .ln_v           ( ln_v           ),
    .ln_last        ( {HW{1'b1}}     ),
    .vs             ( vs             ),
    .frame          ( frame          ),
    .fb_blank       ( 1'b0           ),
    .fb_addr        ( fb_addr        ),
    .fb_din         ( fb_din         ),
    .fb_clr         ( fb_clr         ),
    .fb_done        ( fb_done        ),
    .fb_dout        ( fb_dout        ),
    .rd_addr        ( rd_addr        ),
    .line           ( line           ),
    .scr_we         ( scr_we         ),
    .ddram_clk      (                ),
    .ddram_busy     ( g_busy         ),
    .ddram_burstcnt ( g_burstcnt     ),
    .ddram_addr     ( g_addr         ),
    .ddram_dout     ( ddr_dout       ),
    .ddram_dout_ready( ddr_ready     ),
    .ddram_rd       ( g_rd           ),
    .ddram_din      ( g_din          ),
    .ddram_be       ( g_be           ),
    .ddram_we       ( g_we           ),
    .st_addr        ( 8'd0           ),
    .st_dout        (                )
);

reg         cap_en=0, burst=0;
reg  [ 4:0] beat=0;
reg  [11:0] bidx=0;
wire        cap_busy;
wire [28:0] cap_addr = SLOT + {12'd0,bidx,5'd0};
wire [63:0] cap_din  = { 32'hCA90_0000, 15'd0, bidx, beat };
integer     cap_bursts=0;

always @(posedge clk) begin
    if( !burst && cap_en ) begin
        burst <= 1;
        beat  <= 0;
    end
    if( burst && !cap_busy ) begin
        beat <= beat+5'd1;
        if( &beat ) begin
            burst      <= 0;
            bidx       <= bidx+12'd1;
            cap_bursts <= cap_bursts+1;
        end
    end
end

wire [ 7:0] ddr_burstcnt, ddr_be;
wire [28:0] ddr_addr;
wire        ddr_rd, ddr_we, ddr_lock;
wire [63:0] ddr_din;

jtframe_mister_ddrshare #(.GUARD(GUARD)) uut(
    .rst            ( rst            ),
    .clk            ( clk            ),
    .lhbl           ( lhbl           ),
    .game_rst       ( game_rst       ),
    .game_burstcnt  ( g_burstcnt     ),
    .game_addr      ( g_addr         ),
    .game_rd        ( g_rd           ),
    .game_we        ( g_we           ),
    .game_be        ( g_be           ),
    .game_din       ( g_din          ),
    .game_busy      ( g_busy         ),
    .dout_ready     ( ddr_ready      ),
    .cap_lock       ( burst          ),
    .cap_burstcnt   ( 8'd32          ),
    .cap_addr       ( cap_addr       ),
    .cap_we         ( burst          ),
    .cap_be         ( 8'hff          ),
    .cap_din        ( cap_din        ),
    .cap_busy       ( cap_busy       ),
    .ddr_lock       ( ddr_lock       ),
    .ddr_busy       ( ddr_busy       ),
    .ddr_burstcnt   ( ddr_burstcnt   ),
    .ddr_addr       ( ddr_addr       ),
    .ddr_rd         ( ddr_rd         ),
    .ddr_we         ( ddr_we         ),
    .ddr_be         ( ddr_be         ),
    .ddr_din        ( ddr_din        )
);

reg  [15:0] mem[0:(1<<(HW+VW))-1];
reg         valid[0:(1<<VW)-1];
integer     wleft=0, rleft=0, rwait=0, stall_pct=10, rdlag=0, k;
reg         wcap=0, own_l=0, cap_start=0, lhbl_l=0, check_rd=0;
reg  [28:0] waddr, raddr, gaddr_l;
integer     since_fall=0, reads=0, line_bad=0, checked=0, rdelay=0, max_rdelay=0;

initial for( k=0; k<(1<<VW); k=k+1 ) valid[k]=0;

always @(posedge clk) begin
    ddr_busy  <= ($urandom%100) < stall_pct;
    ddr_ready <= 0;
    lhbl_l    <= lhbl;
    since_fall <= (lhbl_l && !lhbl) ? 0 : since_fall+1;
    if( rleft!=0 ) begin
        if( rwait!=0 ) rwait <= rwait-1;
        else if( $urandom%8!=0 ) begin
            ddr_ready <= 1;
            ddr_dout  <= { 48'd0, mem[raddr[HW+VW-1:0]] };
            raddr     <= raddr+29'd1;
            rleft     = rleft-1;
        end
    end
    if( ddr_rd && ddr_we ) begin $display("read and write at once"); fail(); end
    if( ddr_rd && !ddr_busy ) begin
        if( wleft!=0 || rleft!=0 ) begin $display("read inside another burst"); fail(); end
        raddr = ddr_addr;
        rleft = ddr_burstcnt;
        rwait <= 10+$urandom%20;
        reads = reads+1;
    end
    if( ddr_we && !ddr_busy ) begin
        if( wleft==0 ) begin
            waddr = ddr_addr;
            wleft = ddr_burstcnt;
            wcap  = ddr_addr[28:18]==SLOT[28:18];
            if( wcap && ddr_burstcnt!=32 || !wcap && ddr_burstcnt!=128 ) begin
                $display("wrong burst length"); fail();
            end
        end
        if( wcap ) begin
            if( ddr_din!=={32'hCA90_0000, 15'd0, waddr[16:5], waddr[4:0]} || ddr_be!=8'hff ) begin
                $display("capture beat with wrong data %x at %x", ddr_din, waddr); fail();
            end
        end else begin
            if( uut.own ) begin $display("capture beat inside a game burst"); fail(); end
            if( ddr_be[0] ) mem[waddr[HW+VW-1:0]] = ddr_din[15:0];
        end
        waddr = waddr+29'd1;
        wleft = wleft-1;
    end
    own_l <= uut.own;
    if( uut.own && !own_l ) begin
        if( rleft!=0 ) begin $display("capture with game read data pending"); fail(); end
        if( wleft!=0 && !wcap ) begin $display("capture with a game burst open"); fail(); end
        if( vline>3 && since_fall<GUARD-4 ) begin $display("capture too close after the blank start"); fail(); end
    end
    if( g_rd && uut.own ) begin
        rdelay = rdelay+1;
        if( vline>3 && since_fall<GUARD ) begin $display("the line read waits for the capture"); fail(); end
    end
end

always @(posedge clk) if( fb_done && !rst ) valid[ln_v] <= 1;

always @(posedge clk) if( scr_we && valid[vrender] && check_rd ) begin
    checked = checked+1;
    if( fb_dout[8:0]!==rd_addr ) line_bad = line_bad+1;
end

integer v0, b0, r0, done0, wdone=0;
always @(posedge clk) if( fb_done ) wdone = wdone+1;

initial begin
    repeat(20) @(posedge clk);
    rst = 0;
    wait( vline==4 );
    v0 = wdone;
    wait( vline==24 );
    done0 = wdone-v0;
    cap_en   = 1;
    check_rd = 1;
    b0 = cap_bursts; v0 = wdone;
    wait( vline==44 );
    $display("%0d capture bursts in 20 lines, %0d line writes without and %0d with capture",
        cap_bursts-b0, done0, wdone-v0);
    assert_msg( cap_bursts-b0 >= 140, "the capture has not enough bandwidth" );
    assert_msg( wdone-v0 > done0/2, "the capture starves the object writes" );
    vary = 1;
    repeat(LINE/2) @(posedge clk);
    r0 = reads; b0 = cap_bursts;
    wait( vline==84 );
    repeat(LINE/2) @(posedge clk);
    assert_msg( reads-r0 == 4*40, "a line read was lost" );
    assert_msg( cap_bursts-b0 >= 280, "not enough bandwidth with random writes" );
    vary = 0;
    stall_pct = 30;
    b0 = cap_bursts;
    wait( vline==105 );
    assert_msg( cap_bursts-b0 >= 140, "not enough bandwidth with a busy DDR" );
    assert_msg( checked>5000, "too few pixels read" );
    assert_msg( line_bad==0, "wrong data read back" );
    check_rd = 0;
    cap_en = 0;
    wait( !burst );
    wait( wleft>20 && g_we );
    @(posedge clk) game_rst = 1;
    wleft = 0;
    repeat(20) @(posedge clk);
    wait( rleft==0 && !ddr_ready );
    @(posedge clk); wleft = 0; game_rst = 0;
    cap_en = 1;
    b0 = cap_bursts;
    k  = vline;
    wait( vline==k+4 );
    assert_msg( cap_bursts-b0 >= 14, "the capture is locked out after a reset" );
    pass();
end

initial begin
    #40_000_000;
    $display("timeout");
    fail();
end

endmodule
