`timescale 1ns / 1ps

module test;

`include "test_tasks.vh"

localparam [16:0] PAL_LEN  = 17'd200;
localparam [22:0] CHAR_DST = 23'h1000,
                  CHAR_LEN = 23'd512;
localparam [25:0] CHAR_SRC = 26'h0012340,
                  PAL_SRC  = 26'h0200000;

localparam   MINCLK = 6000;

reg         rst=1, clk=0, char_go=0, pal_go=0, cpu_rd=0;
reg  [25:2] cpu_addr=0;
wire        pal_rd, pal_ok, char_rd, char_ok, cpu_ok, gfx_rd, gfx_ok;
wire [25:1] pal_addr;
wire [25:2] char_addr, gfx_addr;
wire [31:0] gfx_data;
wire [17:1] dst_addr;
wire [15:0] dst_din;
wire [ 1:0] dst_we;
wire        pal_busy, pal_done, char_busy, char_done;
wire        tiles_rd, tiles_we;
reg         tiles_ok=0;
wire [22:2] tiles_addr;
wire [31:0] tiles_din;
wire [ 3:0] tiles_dsn;
reg  [31:0] tiles_data=0;

always #5 clk = ~clk;

function [31:0] rom( input [25:2] a );
    rom = { a[15:2], 2'd0, ~a[15:2], 2'd1 } ^ { 8'd0, a };
endfunction

reg         rd_l=0, cache_ok=0, ok_hold=0;
reg  [ 3:0] lat=0;
reg  [31:0] hold=0;
reg  [25:2] addr_l=0;
assign gfx_ok   = cache_ok | ok_hold;
assign gfx_data = hold;

always @(posedge clk) begin
    rd_l     <= gfx_rd;
    cache_ok <= 0;
    if( gfx_rd && !rd_l && lat==0 ) begin
        lat    <= 4'd3 + ($random&4'd3);
        addr_l <= gfx_addr;
    end
    if( lat!=0 ) begin
        lat <= lat-1'd1;
        if( lat==1 ) begin
            cache_ok <= 1;
            hold     <= rom(addr_l);
        end
    end
    if( !gfx_rd  ) ok_hold <= 0;
    if( cache_ok ) ok_hold <= 1;
end

jtcps3_gfxbus uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cpu_rd     ( cpu_rd    ),
    .cpu_addr   ( cpu_addr  ),
    .cpu_ok     ( cpu_ok    ),
    .pal_rd     ( pal_rd    ),
    .pal_addr   ( pal_addr[25:2] ),
    .pal_ok     ( pal_ok    ),
    .char_rd    ( char_rd   ),
    .char_addr  ( char_addr ),
    .char_ok    ( char_ok   ),
    .gfx_rd     ( gfx_rd    ),
    .gfx_addr   ( gfx_addr  ),
    .gfx_ok     ( gfx_ok    )
);

jtcps3_paldma #(.MINCLK(MINCLK)) u_paldma(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .src        ( (PAL_SRC>>1) + 32'h20_0000 ),
    .dst        ( 17'd0     ),
    .fade       ( 32'd0     ),
    .len        ( PAL_LEN[15:0] ),
    .len_hi     ( 1'b0      ),
    .go         ( pal_go    ),
    .src_rd     ( pal_rd    ),
    .src_addr   ( pal_addr  ),
    .src_dout   ( pal_addr[1] ? gfx_data[15:0] : gfx_data[31:16] ),
    .src_ok     ( pal_ok    ),
    .dst_addr   ( dst_addr  ),
    .dst_din    ( dst_din   ),
    .dst_we     ( dst_we    ),
    .busy       ( pal_busy  ),
    .done       ( pal_done  )
);

jtcps3_chardma #(.DMA_XOR_K(2'd0),.MINCLK(MINCLK)) u_chardma(
    .rst            ( rst       ),
    .clk            ( clk       ),
    .chardma_src_lo ( 16'd0     ),
    .chardma_src_hi ( 6'd0      ),
    .chardma_go     ( char_go   ),
    .zipchar_ok     ( char_ok   ),
    .zipchar_data   ( gfx_data  ),
    .zipchar_addr   ( char_addr ),
    .zipchar_rd     ( char_rd   ),
    .tiles_ok       ( tiles_ok  ),
    .tiles_data     ( tiles_data),
    .tiles_rd       ( tiles_rd  ),
    .tiles_addr     ( tiles_addr),
    .tiles_we       ( tiles_we  ),
    .tiles_din      ( tiles_din ),
    .tiles_dsn      ( tiles_dsn ),
    .busy           ( char_busy ),
    .done           ( char_done )
);

reg  [31:0] cram[0:8191];
integer     k;
always @(posedge clk) begin
    tiles_ok <= tiles_rd & ~tiles_ok;
    if( tiles_rd && !tiles_ok ) begin
        tiles_data <= cram[tiles_addr[14:2]];
        if( tiles_we ) for( k=0; k<4; k=k+1 )
            if( !tiles_dsn[k] ) cram[tiles_addr[14:2]][k*8+:8] <= tiles_din[k*8+:8];
    end
end

reg  [15:0] pal[0:1023];
integer     pal_dones=0, char_dones=0, pal_len=0, char_len=0;
always @(posedge clk) begin
    if( dst_we==2'b11 ) pal[dst_addr[10:1]] <= dst_din;
    pal_len  = pal_go  ? 0 : pal_len +1;
    char_len = char_go ? 0 : char_len+1;
    if( pal_done  ) begin
        pal_dones = pal_dones+1;
        assert_msg( pal_len >= MINCLK, "Palette DMA ended too soon" );
    end
    if( char_done ) begin
        char_dones = char_dones+1;
        assert_msg( char_len >= MINCLK, "Character DMA ended too soon" );
    end
end

task clear;
    integer i;
begin
    for( i=0; i<8192; i=i+1 ) cram[i] = 0;
    for( i=0; i<1024; i=i+1 ) pal[i]  = 0;
    cram[0]    = (CHAR_LEN>>3)-1;
    cram[1]    = CHAR_DST>>3;
    cram[2]    = (CHAR_SRC+32'h40_0000)>>1;
    cram[3]    = 32'h0100_0000;
    pal_dones  = 0;
    char_dones = 0;
end
endtask

task check;
    integer i;
    reg [31:0] w;
    reg [25:0] a;
    reg [22:0] d;
    reg [ 7:0] good, got;
begin
    for( i=0; i<CHAR_LEN; i=i+1 ) begin
        a    = CHAR_SRC+i;
        w    = rom(a[25:2]);
        good = a[1:0]==0 ? w[31:24] : a[1:0]==1 ? w[23:16] : a[1:0]==2 ? w[15:8] : w[7:0];
        d    = CHAR_DST+i;
        w    = cram[d[14:2]];
        got  = w[(3-d[1:0])*8+:8];
        if( got!==good ) $display("character byte %0d: %h instead of %h", i, got, good);
        assert_msg( got===good, "Wrong character data" );
    end
    for( i=0; i<PAL_LEN; i=i+1 ) begin
        a = PAL_SRC + ((i^1)<<1);
        w = rom(a[25:2]);
        if( pal[i^1]!==(a[1] ? w[15:0] : w[31:16]) ) $display("palette %0d: %h", i, pal[i^1]);
        assert_msg( pal[i^1]===(a[1] ? w[15:0] : w[31:16]), "Wrong palette data" );
    end
end
endtask

task run( input pal_first, input integer delay );
    integer timeout;
begin
    clear;
    @(negedge clk) if( pal_first ) pal_go  = 1; else char_go = 1;
    if( delay!=0 ) begin
        @(negedge clk) begin pal_go = 0; char_go = 0; end
        repeat( delay-1 ) @(negedge clk);
    end
    if( pal_first ) char_go = 1; else pal_go = 1;
    @(negedge clk) begin pal_go = 0; char_go = 0; end
    timeout = 0;
    while( pal_dones==0 || char_dones==0 ) begin
        @(negedge clk) timeout = timeout+1;
        if( timeout==200_000 ) $display("Palette DMA %0d, character DMA %0d", pal_dones, char_dones);
        assert_msg( timeout<200_000, "A DMA did not finish");
    end
    repeat(20) @(negedge clk);
    check;
end
endtask

initial begin
    @(negedge rst);
    forever begin
        repeat( 200+{$random}%300 ) @(negedge clk);
        cpu_addr = $random;
        cpu_rd   = 1;
        while( !cpu_ok ) @(negedge clk);
        assert_msg( gfx_data===rom(cpu_addr), "Wrong CPU data" );
        cpu_rd   = 0;
    end
end

integer n;

initial begin
    repeat(10) @(posedge clk);
    rst = 0;
    repeat(10) @(posedge clk);
    for( n=0; n<60; n=n+1 ) begin
        run( 1'b0, n );
        run( 1'b1, n );
    end
    pass();
end

endmodule
