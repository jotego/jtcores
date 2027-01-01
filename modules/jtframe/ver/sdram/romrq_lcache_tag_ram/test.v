`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg rst, clk, clr;
reg [15:0] addr, addr64;
reg cs, we, dst, rdy;
reg cs64, we64, dst64, rdy64;
reg [15:0] din, din64;
wire req, ok, req64, ok64;
wire [15:0] dout;
wire [63:0] dout64;
wire [21:0] sdram_addr, sdram_addr64;

reg [18:0] byte_addr;
reg byte_cs, byte_we, byte_dst, byte_rdy, byte_clr;
reg [15:0] byte_din;
wire byte_req, byte_ok;
wire [7:0] byte_dout;
wire [21:0] byte_sdram_addr;

always #5 clk = ~clk;

jtframe_romrq_lcache #(
    .SDRAMW    ( 22   ),
    .AW        ( 16   ),
    .DW        ( 16   ),
    .CACHE_SIZE( 2048 ),
    .BURSTLEN  ( 32   ),
    .TAG_RAM   ( 1    )
) uut (
    .rst        ( rst        ),
    .clk        ( clk        ),
    .clr        ( clr        ),
    .offset     ( 22'd0      ),
    .din        ( din        ),
    .din_ok     ( rdy        ),
    .dst        ( dst        ),
    .we         ( we         ),
    .req        ( req        ),
    .sdram_addr ( sdram_addr ),
    .addr       ( addr       ),
    .addr_ok    ( cs         ),
    .data_ok    ( ok         ),
    .dout       ( dout       )
);

jtframe_romrq_lcache #(
    .SDRAMW    ( 22   ),
    .AW        ( 16   ),
    .DW        ( 64   ),
    .CACHE_SIZE( 1024 ),
    .BURSTLEN  ( 64   ),
    .TAG_RAM   ( 1    )
) uut_quad (
    .rst        ( rst           ),
    .clk        ( clk           ),
    .clr        ( 1'b0          ),
    .offset     ( 22'd0         ),
    .din        ( din64         ),
    .din_ok     ( rdy64         ),
    .dst        ( dst64         ),
    .we         ( we64          ),
    .req        ( req64         ),
    .sdram_addr ( sdram_addr64  ),
    .addr       ( addr64        ),
    .addr_ok    ( cs64          ),
    .data_ok    ( ok64          ),
    .dout       ( dout64        )
);

jtframe_romrq #(
    .SDRAMW    ( 22   ),
    .AW        ( 19   ),
    .DW        ( 8    ),
    .CACHE_SIZE( 1024 ),
    .CACHE_LARGE( 1   ),
    .BURSTLEN  ( 64   ),
    .TAG_RAM   ( 1    ),
    .LATCH     ( 1    )
) uut_byte (
    .rst        ( rst             ),
    .clk        ( clk             ),
    .clr        ( byte_clr        ),
    .offset     ( 22'h380000      ),
    .din        ( byte_din        ),
    .din_ok     ( byte_rdy        ),
    .dst        ( byte_dst        ),
    .we         ( byte_we         ),
    .req        ( byte_req        ),
    .sdram_addr ( byte_sdram_addr ),
    .addr       ( byte_addr       ),
    .addr_ok    ( byte_cs         ),
    .data_ok    ( byte_ok         ),
    .dout       ( byte_dout       )
);

task byte_miss(input [18:0] a, input [21:0] expected);
    begin
        @(negedge clk); byte_addr=a; byte_cs=1;
        @(posedge clk); #1;
        assert_msg(!byte_ok && !byte_req, "latched lookup bypassed the register");
        @(posedge clk); #1;
        assert_msg(!byte_ok && byte_req && byte_sdram_addr==expected, "latched miss address mismatch");
    end
endtask

task byte_fill(input [63:0] data, input [18:0] last_addr);
    integer i;
    begin
        for(i=0; i<4; i=i+1) begin
            @(negedge clk);
            byte_we=1; byte_dst=i==0; byte_rdy=i==3;
            byte_din=data[16*i+:16];
            if(i==3) byte_addr=last_addr;
            @(posedge clk); #1;
            assert_msg(!byte_req, "duplicate request during fill");
            if(i!=3) assert_msg(!byte_ok, "response before last beat");
        end
        @(negedge clk); byte_we=0; byte_rdy=0;
    end
endtask

task byte_response(input [7:0] expected);
    begin
        repeat(3) begin
            #1 assert_msg(byte_ok && !byte_req && byte_dout==expected, "latched fill response mismatch");
            @(posedge clk);
        end
    end
endtask

task byte_hit(input [18:0] a, input [7:0] expected);
    begin
        @(negedge clk); byte_addr=a; byte_cs=1;
        @(posedge clk); #1;
        assert_msg(!byte_ok && !byte_req, "latched hit reused the previous line");
        @(posedge clk); #1;
        assert_msg(byte_ok && !byte_req && byte_dout==expected, "latched hit mismatch");
    end
endtask

task finish_fill(input [15:0] first, input [15:0] second);
    begin
        // TAG_RAM adds a registered tag lookup, so let the request be
        // captured before modelling the controller selecting its slot.
        @(posedge clk);
        @(negedge clk); we=1; dst=1; din=first;
        @(negedge clk); dst=0; din=second; rdy=1;
        @(negedge clk); we=0; rdy=0;
    end
endtask

task finish_quad_fill;
    begin
        @(posedge clk);
        @(negedge clk); we64=1; dst64=1; din64=16'h1122;
        @(negedge clk); dst64=0; din64=16'h3344;
        @(negedge clk); din64=16'h5566;
        @(negedge clk); din64=16'h7788; rdy64=1;
        @(negedge clk); we64=0; rdy64=0;
    end
endtask

task request_quad_line(input [15:0] new_addr, input [21:0] expected_sdram_addr);
    begin
        @(negedge clk); addr64=new_addr; cs64=1;
        #1 assert_msg(!req64, "quad tag RAM request must wait for the clocked lookup");
        @(posedge clk); #1;
        assert_msg(req64, "quad tag RAM miss request missing after lookup");
        assert_msg(sdram_addr64==expected_sdram_addr, "quad tag RAM request address is wrong");
    end
endtask

task request_line(input [15:0] new_addr, input [21:0] expected_sdram_addr);
    begin
        @(negedge clk); addr=new_addr; cs=1;
        #1 assert_msg(!req, "tag RAM request must wait for the clocked lookup");
        @(posedge clk); #1;
        assert_msg(req, "tag RAM miss request missing after lookup");
        assert_msg(sdram_addr==expected_sdram_addr, "tag RAM request address is wrong");
    end
endtask

initial begin
    clk=0; rst=1; clr=0;
    addr=0; cs=0; we=0; dst=0; rdy=0; din=0;
    addr64=0; cs64=0; we64=0; dst64=0; rdy64=0; din64=0;
    byte_addr=0; byte_cs=0; byte_we=0; byte_dst=0; byte_rdy=0; byte_clr=0; byte_din=0;
    repeat(3) @(posedge clk);
    rst=0;

    request_line(16'h0040, 22'h040);
    finish_fill(16'h3412, 16'h7856);
    // The tag written by the fill is read back through the synchronous tag
    // RAM before it can validate the synchronous data RAM output.
    @(posedge clk); #1;
    @(posedge clk); #1;
    assert_msg(ok && dout==16'h3412, "filled tag RAM line did not return first word");

    @(negedge clk); cs=0;
    @(posedge clk);
    request_line(16'h0042, 22'h042);
    finish_fill(16'habcd, 16'hef01);
    repeat(2) @(posedge clk);
    #1 assert_msg(ok && dout==16'habcd, "second hit line was not filled");
    repeat(3) begin
        @(negedge clk); addr=16'h0040;
        @(posedge clk); #1;
        assert_msg(ok && !req && dout==16'h3412, "continuous hit lost first line");
        @(negedge clk); addr=16'h0043;
        @(posedge clk); #1;
        assert_msg(ok && !req && dout==16'hef01, "continuous hit lost second line");
    end

    // Remove the previous response first, so the next assertion observes
    // only the new address rather than the registered result it replaces.
    @(negedge clk); cs=0;
    @(posedge clk);
    @(negedge clk); addr=16'h0041; cs=1;
    #1 assert_msg(!ok, "tag RAM hit must not be combinational");
    @(posedge clk); #1;
    assert_msg(!ok, "tag RAM hit must take an extra clock");
    @(posedge clk); #1;
    assert_msg(ok && !req && dout==16'h7856, "tag/data RAM hit is not aligned");

    // A client glitching its address while the controller delays accepting a
    // miss may see an invalid dout, but it must not redirect the cache fill.
    // The pending request owns the line and tag until the fill completes.
    @(negedge clk); cs=0;
    @(posedge clk);
    request_line(16'h0440, 22'h440);
    @(negedge clk); addr=16'h0002;
    @(negedge clk); addr=16'h0204;
    @(negedge clk); addr=16'h0a06;
    finish_fill(16'habcd, 16'hef01);
    cs=0; addr=16'h0440;
    @(posedge clk);
    @(negedge clk); cs=1;
    @(posedge clk); #1;
    @(posedge clk); #1;
    assert_msg(ok && !req && dout==16'habcd,
               "address glitch corrupted the filled cache line");

    @(negedge clk); clr=1;
    @(negedge clk); clr=0;
    @(posedge clk); #1;
    assert_msg(req, "cache clear did not invalidate synchronous tag RAM line");
    @(negedge clk); cs=0;

    request_quad_line(16'h0080, 22'h080);
    finish_quad_fill();
    @(posedge clk); #1;
    @(posedge clk); #1;
    assert_msg(ok64 && !req64 && dout64==64'h7788_5566_3344_1122,
               "filled quad tag RAM line did not return both lanes");

    @(negedge clk); cs64=0;
    @(posedge clk);
    @(negedge clk); addr64=16'h0280; cs64=1;
    @(posedge clk); #1;
    assert_msg(req64, "quad tag RAM conflict did not miss");
    assert_msg(sdram_addr64==22'h280, "quad tag RAM conflict address is wrong");
    finish_quad_fill();
    @(posedge clk); #1;
    @(posedge clk); #1;
    assert_msg(ok64 && dout64==64'h7788_5566_3344_1122,
               "quad tag RAM conflict line data is wrong");

    @(negedge clk); cs64=0;
    @(posedge clk);
    request_quad_line(16'h0080, 22'h080);
    @(negedge clk); cs64=0;

    byte_miss(19'h00007, 22'h380000);
    @(negedge clk); byte_addr=19'h00410;
    repeat(3) begin
        @(posedge clk); #1;
        assert_msg(byte_req && !byte_ok && byte_sdram_addr==22'h380000, "pending miss moved");
    end
    @(negedge clk); byte_addr=19'h00007;
    byte_fill(64'h7766554433221100, 19'h00007);
    byte_response(8'h77);
    byte_miss(19'h0000a, 22'h380004);
    byte_fill(64'hffeeddccbbaa9988, 19'h0000a);
    byte_response(8'haa);
    @(negedge clk); byte_addr=19'h0000d;
    @(posedge clk); #1;
    assert_msg(byte_ok && !byte_req && byte_dout==8'hdd, "latched byte selection used the previous offset");
    byte_hit(19'h00000, 8'h00);
    byte_hit(19'h0000f, 8'hff);
    byte_hit(19'h00005, 8'h55);
    byte_miss(19'h00405, 22'h380200);
    byte_fill(64'h1716151413121110, 19'h00405);
    byte_response(8'h15);
    @(negedge clk); byte_cs=0;
    @(posedge clk);
    byte_hit(19'h00405, 8'h15);
    @(negedge clk); byte_cs=0; byte_clr=1;
    @(negedge clk); byte_clr=0;
    byte_miss(19'h00405, 22'h380200);
    byte_fill(64'h1716151413121110, 19'h00405);
    byte_response(8'h15);
    byte_miss(19'h00005, 22'h380000);
    byte_fill(64'h7766554433221100, 19'h00405);
    #1 assert_msg(!byte_ok, "fill acknowledged the displaced tag");
    @(posedge clk); #1;
    assert_msg(!byte_ok, "old tag qualified data from its replacement");
    assert_msg(byte_req && byte_sdram_addr==22'h380200, "displaced line was not requested again");

    pass();
end

endmodule
