`timescale 1ns / 1ps

// jtframe_dwnld with per-entry destination tables (BALUT_MAP=1), laid out
// like CPS2: head (maincpu) -> bank 0 @0, entry 0 (audiocpu) -> bank 0 at a
// byte offset, entry 1 (qsound) -> bank 1, entry 2 (gfx) interleaved over
// banks 2/3 in 8 MB pieces, entry 3 (a region absent from the set, so it has
// the start of entry 4, as jtframe mra writes it) -> never selected, entry 4
// (firmware) -> PROM. uut uses SWAB=1, as memgen emits it, and uut_be SWAB=0

module test;

`include "test_tasks.vh"

localparam SDRAMW  = 24,
           HEADER  = 64,
           LUTSH   = 10,
           NENTRY  = 5,
           SND_OFS = 27'h70_0000;
// entry starts in kB, relative to the end of the header
localparam [15:0] K0 = 16'h0100,    // audiocpu
                  K1 = 16'h0140,    // qsound
                  K2 = 16'h0200,    // gfx, 32 MB
                  K3 = 16'h8200,    // absent region: same start as entry 4
                  K4 = 16'h8200;    // firmware
localparam [26:0] S0 = {K0,10'd0}, S1 = {K1,10'd0}, S2 = {K2,10'd0}, S4 = {K4,10'd0};
localparam [8*3-1:0]  BA   = { 3'd7, 3'd6, 3'd5, 3'd0, 3'd3, 3'd2, 3'd1, 3'd0 };
localparam [8*27-1:0] OFS  = { 189'd0, SND_OFS };
localparam [7:0]      PROM = 8'h10;
localparam [8*5-1:0]  ILV  = { 25'd0, 5'd23, 10'd0 };

reg         clk = 0, ioctl_rom = 1, ioctl_wr = 0, sdram_ack = 0, ack_en = 0;
reg  [26:0] ioctl_addr = 0;
reg  [ 7:0] ioctl_dout = 0;
wire [ 7:0] dout_be;
reg  [ 1:0] ack_wait = 0;

wire [SDRAMW-1:1] prog_addr, prog_addr_be;
wire [15:0]       prog_data, prog_data_be;
wire [ 1:0]       prog_mask, prog_ba, prog_mask_be, prog_ba_be;
wire              prog_we, prom_we, header, prog_we_be, prom_we_be;

// expected writes: {prom, ba, byte address, data}
reg  [ 2+27+8:0] exp_sd[0:255], exp_pr[0:255];
integer          sd_wr=0, sd_rd=0, pr_wr=0, pr_rd=0, n, bp, pend_cnt=0, seed=7;
reg  [SDRAMW-1:1] last_prom_addr;
reg  [ 7:0]       last_prom_data;
reg               last_prom_we=0;

always #5 clk = ~clk;

// big-endian header table copy for the BALUT_REVERSE=0 instance
assign dout_be = ioctl_addr >= 2*NENTRY ? ioctl_dout : header_byte(ioctl_addr^27'd1);

function [7:0] header_byte(input [26:0] a);
    reg [15:0] w;
begin
    case( a[3:1] )
        0: w = K0; 1: w = K1; 2: w = K2; 3: w = K3; 4: w = K4;
        default: w = 16'h5a5a;
    endcase
    header_byte = a[0] ? w[15:8] : w[7:0];
end
endfunction

// reference model: file offset (without header) -> destination
task model(input [26:0] a, output prom, output [1:0] ba, output [26:0] ba_addr);
    reg [26:0] rel;
begin
    prom = 0; ba = 0; ba_addr = a;
    if( a >= S4 ) begin
        prom = 1; ba_addr = { 4'd0, a[SDRAMW-2:0] };
    end else if( a >= S2 ) begin
        rel     = a - S2;
        ba      = 2'd2 + rel[23];
        ba_addr = { 3'd0, rel[24], rel[22:0] };
    end else if( a >= S1 ) begin
        ba = 1; ba_addr = a - S1;
    end else if( a >= S0 ) begin
        ba_addr = a - S0 + SND_OFS;
    end
end
endtask

// with back-pressure, the producer waits while a write is pending, as
// the ioctl side must not send more than one byte ahead of the SDRAM
task write_byte(input [26:0] addr, input [7:0] data, input integer idle);
begin
    @(negedge clk);
    while( uut.pend_we ) @(negedge clk);
    ioctl_addr = addr;
    ioctl_dout = data;
    ioctl_wr   = 1;
    @(negedge clk);
    ioctl_wr   = 0;
    repeat(idle) @(negedge clk);
end
endtask

task load(input [26:0] a, input [7:0] d);
    reg        prom;
    reg [ 1:0] ba;
    reg [26:0] ba_addr;
begin
    model(a, prom, ba, ba_addr);
    if( prom ) begin exp_pr[pr_wr[7:0]] = {prom,ba,ba_addr,d}; pr_wr=pr_wr+1; end
    else       begin exp_sd[sd_wr[7:0]] = {prom,ba,ba_addr,d}; sd_wr=sd_wr+1; end
    write_byte(HEADER+a, d, ack_en ? 0 : 4);
end
endtask

// SDRAM side: acknowledges each write after 0-3 cycles
always @(posedge clk) begin
    if( sdram_ack ) begin
        sdram_ack <= 0;
        ack_wait  <= ack_en ? $random(seed) : 2'd0;
    end else if( prog_we ) begin
        if( ack_wait==0 ) sdram_ack <= 1; else ack_wait <= ack_wait-2'd1;
    end
end

// checker
always @(posedge clk) begin
    if( prog_we && sdram_ack ) begin
        if( sd_rd==sd_wr ) begin $display("Unexpected SDRAM write"); fail(); end
        n = sd_rd[7:0];
        if( prog_ba!=exp_sd[n][36:35] || prog_addr!=exp_sd[n][9+:SDRAMW-1] ||
            prog_mask!=(exp_sd[n][8] ? 2'b01 : 2'b10) || // SWAB=1: lanes swapped
            prog_data!={2{exp_sd[n][7:0]}} ) begin
            $display("SDRAM write #%0d: got ba=%0d addr=%h mask=%b data=%h, expected ba=%0d byte addr=%h data=%h",
                sd_rd, prog_ba, prog_addr, prog_mask, prog_data, exp_sd[n][36:35], exp_sd[n][34:8], exp_sd[n][7:0]);
            fail();
        end
        sd_rd = sd_rd+1;
    end
    last_prom_we <= prom_we;
    if( prom_we && (!last_prom_we || prog_addr!=last_prom_addr || prog_data[7:0]!=last_prom_data) ) begin
        last_prom_addr <= prog_addr;
        last_prom_data <= prog_data[7:0];
        if( pr_rd==pr_wr ) begin $display("Unexpected PROM write"); fail(); end
        n = pr_rd[7:0];
        if( prog_we || prog_addr!=exp_pr[n][8+:SDRAMW-1] || prog_data!={2{exp_pr[n][7:0]}} ) begin
            $display("PROM write #%0d: got addr=%h data=%h, expected addr=%h data=%h",
                pr_rd, prog_addr, prog_data, exp_pr[n][8+:SDRAMW-1], exp_pr[n][7:0]);
            fail();
        end
        pr_rd = pr_rd+1;
    end
    // both header byte orders must give the same result, with the byte lanes
    // swapped because only uut has SWAB=1
    if( {prog_addr,prog_data,prog_mask[0],prog_mask[1],prog_we,prog_ba,prom_we} !==
        {prog_addr_be,prog_data_be,prog_mask_be,prog_we_be,prog_ba_be,prom_we_be} ) begin
        $display("BALUT_REVERSE=0 and BALUT_REVERSE=1 instances differ: %h %h %b %b %d %b / %h %h %b %b %d %b",prog_addr,prog_data,prog_mask,prog_we,prog_ba,prom_we,prog_addr_be,prog_data_be,prog_mask_be,prog_we_be,prog_ba_be,prom_we_be); fail();
    end
    if( uut.use_ioctl_wr && uut.sdram_pending && !uut.is_prom ) pend_cnt = pend_cnt+1;
    // the downloader holds a single pending write
    if( uut.pend_we && uut.sdram_pending && uut.use_ioctl_wr && !uut.is_prom ) begin
        $display("Test bench overran the pending write"); fail();
    end
end

task drain;
    integer t;
begin
    for( t=0; t<100 && (sd_rd!=sd_wr || pr_rd!=pr_wr); t=t+1 ) @(posedge clk);
    if( sd_rd!=sd_wr || pr_rd!=pr_wr ) begin
        $display("Missing writes: SDRAM %0d of %0d, PROM %0d of %0d", sd_rd, sd_wr, pr_rd, pr_wr);
        fail();
    end
end
endtask

task segment(input [26:0] base, input [26:0] len);
    integer   i;
    reg [26:0] r;
begin
    load(base, 8'h11); load(base+1, 8'h22);
    load(base+len-2, 8'h33); load(base+len-1, 8'h44);
    for( i=0; i<6; i=i+1 ) begin
        r = $random(seed);
        load(base + r%len, r[26:19]);
    end
end
endtask

initial begin
    repeat (2) @(negedge clk);
    for( n=0; n<HEADER; n=n+1 ) write_byte(n, header_byte(n), n==HEADER-1 ? 0 : 1);
    for( bp=0; bp<2; bp=bp+1 ) begin
        ack_en = bp[0];
        $display("Back-pressure %s", ack_en ? "on" : "off");
        segment( 0, S0 );                       // head: bank 0 @0
        segment( S0, S1-S0 );                   // entry 0: bank 0 @SND_OFS
        segment( S1, S2-S1 );                   // entry 1: bank 1
        load( S2+27'h7f_fffe, 8'h55 ); load( S2+27'h7f_ffff, 8'h66 );   // gfx piece 0 end
        load( S2+27'h80_0000, 8'h77 ); load( S2+27'h80_0001, 8'h88 );   // piece 1 start, bank 3
        load( S2+27'hff_ffff, 8'h99 ); load( S2+27'h100_0000, 8'haa );  // piece 1 end, piece 2
        load( S2+27'h180_0002, 8'hbb );                                 // piece 3
        segment( S2, S4-S2 );                   // entry 2: banks 2/3, 32 MB
        drain;
    end
    $display("%0d bytes waited for the SDRAM", pend_cnt);
    assert_msg( pend_cnt>10, "back-pressure was not exercised" );
    ack_en = 0;
    // entry 4: PROM, it wins over entry 3, which has the same start
    load( S4, 8'hc1 ); load( S4+1, 8'hc2 ); load( S4+27'h1234, 8'hc3 );
    drain;
    $display("%0d SDRAM writes and %0d PROM writes checked", sd_rd, pr_rd);
    pass();
end

jtframe_dwnld #(
    .SDRAMW        ( SDRAMW ),
    .HEADER        ( HEADER ),
    .SWAB          ( 1      ),
    .BALUT         ( 1      ),
    .BALUT_LEN     ( NENTRY ),
    .LUTSH         ( LUTSH  ),
    .BALUT_MAP     ( 1      ),
    .BALUT_BA      ( BA     ),
    .BALUT_OFS     ( OFS    ),
    .BALUT_PROM    ( PROM   ),
    .BALUT_ILV     ( ILV    )
) uut(
    .clk        ( clk        ),
    .ioctl_rom  ( ioctl_rom  ),
    .ioctl_addr ( ioctl_addr ),
    .ioctl_dout ( ioctl_dout ),
    .ioctl_wr   ( ioctl_wr   ),
    .prog_addr  ( prog_addr  ),
    .prog_data  ( prog_data  ),
    .prog_mask  ( prog_mask  ),
    .prog_we    ( prog_we    ),
    .prog_rd    (            ),
    .prog_ba    ( prog_ba    ),
    .gfx4_en    ( 1'b0       ),
    .gfx8_en    ( 1'b0       ),
    .gfx16_en   ( 1'b0       ),
    .gfx16b_en  ( 1'b0       ),
    .gfx16c_en  ( 1'b0       ),
    .prom_we    ( prom_we    ),
    .header     ( header     ),
    .sdram_ack  ( sdram_ack  )
);

jtframe_dwnld #(
    .SDRAMW        ( SDRAMW ),
    .HEADER        ( HEADER ),
    .BALUT         ( 1      ),
    .BALUT_LEN     ( NENTRY ),
    .BALUT_REVERSE ( 0      ),
    .LUTSH         ( LUTSH  ),
    .BALUT_MAP     ( 1      ),
    .BALUT_BA      ( BA     ),
    .BALUT_OFS     ( OFS    ),
    .BALUT_PROM    ( PROM   ),
    .BALUT_ILV     ( ILV    )
) uut_be(
    .clk        ( clk          ),
    .ioctl_rom  ( ioctl_rom    ),
    .ioctl_addr ( ioctl_addr   ),
    .ioctl_dout ( dout_be      ),
    .ioctl_wr   ( ioctl_wr     ),
    .prog_addr  ( prog_addr_be ),
    .prog_data  ( prog_data_be ),
    .prog_mask  ( prog_mask_be ),
    .prog_we    ( prog_we_be   ),
    .prog_rd    (              ),
    .prog_ba    ( prog_ba_be   ),
    .gfx4_en    ( 1'b0         ),
    .gfx8_en    ( 1'b0         ),
    .gfx16_en   ( 1'b0         ),
    .gfx16b_en  ( 1'b0         ),
    .gfx16c_en  ( 1'b0         ),
    .prom_we    ( prom_we_be   ),
    .header     (              ),
    .sdram_ack  ( sdram_ack    )
);

endmodule
