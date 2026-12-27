// SPDX-License-Identifier: GPL-3.0-or-later
// Drive the display side with scaled LCD columns and HDMI rows. A separate
// 8 MHz producer emulates a core writing 384 of every 512 source pixels.
`timescale 1ns/1ps
module fb_tb;
reg clk=0, rst=1, display=0, host=0;
reg [17:0] address=0, haddr=0;
wire [11:0] pixel, hdata;
wire pop, hdone, sram_ceN, sram_weN, sram_oeN, sram_dataDir;
wire [1:0] sram_writeMaskN;
wire [17:0] sram_address;
wire [15:0] sram_dataOut;
wire [15:0] sram_dataIn;
gamebub_sram_pins #(.OUT_NS(11.0), .OE_NS(11.0), .IN_NS(9.0)) sram(.*);
// Keep the expected image independent of the chip's write model.
reg [15:0] mem[0:262143];
task automatic preload(input [17:0] a, input [15:0] data);
    mem[a]=data;
    sram.chip.preload(a,data);
endtask
integer produced=0, consumed=0, written=0, peak=0, requests=0;
integer pixels=0, source=0;
reg feed=1;
wire valid = produced!=consumed;
wire [17:0] waddr = {1'b1,consumed[16:0]};
function automatic [11:0] color(input [17:0] a);
    color = a[11:0] ^ {a[17:12],6'd0};
endfunction
wire [11:0] wdata = color(waddr);
jtframe_gamebub_fb dut(.*);
realtime half_period=16.0;
always #(half_period) clk = ~clk;
always #125 if (!rst && feed) begin
    if (source%512<384) produced<=produced+1;
    source=source+1;
end
always @(posedge clk) if (!rst) begin
    if (pop) consumed<=consumed+1;
    if (produced-consumed>peak) peak=produced-consumed;
    if (produced-consumed>=1024) $fatal(1,"Write FIFO overflow");
    if (hdone) begin
        if (!host || hdata!==mem[haddr][11:0]) $fatal(1,"Host read");
        requests<=requests+1;
        host<=0;
    end else if (!host && $urandom_range(0,255)==0) begin
        haddr<=$urandom_range(0,131071);
        host<=1;
    end
end

time changed, asserted;
always @(sram_address,sram_dataOut,sram_dataDir) begin
    if (!rst && !sram_weN) $fatal(1,"Bus changed during write");
    changed=$time;
end
always @(negedge sram_weN) if (!rst) begin
    if (!sram_dataDir || !sram_oeN || $time-changed<12) $fatal(1,"SRAM setup");
    asserted=$time;
end
always @(posedge sram_weN) if (!rst) begin
    if (sram_writeMaskN || !sram_oeN || !sram_dataDir || $time-asserted<12)
        $fatal(1,"SRAM strobe");
    if (sram_address!=={1'b1,written[16:0]} || sram_dataOut!=={4'b0,color(sram_address)})
        $fatal(1,"SRAM write %h %h",sram_address,sram_dataOut);
    mem[sram_address]=sram_dataOut;
    written=written+1;
end

reg [11:0] expected[0:3];
reg [3:0] check=0;
always @(posedge clk) begin
    check<={check[2:0],display};
    expected[0]<=mem[address][11:0];
    for(integer i=1;i<4;i++) expected[i]<=expected[i-1];
    #1;
    if (sram_dataDir && !sram_oeN) $fatal(1,"Bus contention");
    if (check[3]) begin
        if (pixel!==expected[3]) $fatal(1,"Pixel %d got %h expected %h",pixels,pixel,expected[3]);
        pixels=pixels+1;
    end
end

task automatic scan(input integer width,height,out_width,out_height,total, input bit rotated);
    integer rows, cols, offset, porch, x;
    begin
        // Stress the 32 ns LCD budget and the 27.03 MHz HDMI clock.
        half_period=rotated ? 16.0 : 18.497;
        rows=rotated ? out_width : out_height;
        cols=rotated ? out_height : out_width;
        offset=((rotated ? 480 : 720)-cols)/2;
        // Rev 4 has four sync clocks and a back porch of up to 126.
        // HDMI wraps the blanking coordinates to the start of the next row.
        porch=rotated ? 130 : total-720;
        for(integer y=0;y<rows;y++) begin
            for(integer h=0;h<total;h++) begin
                @(negedge clk);
                x=((h-porch+4) & 1023)-offset;
                display=x>=0 && x<cols;
                address=rotated ? (x*height/out_height)*width+y*width/out_width
                                : (y*height/out_height)*width+x*width/out_width;
            end
        end
    end
endtask

task automatic read_first(input bit page);
    begin
        @(negedge clk);
        address={page,17'd0};
        display=1;
        @(negedge clk);
        display=0;
        repeat(8) @(negedge clk);
    end
endtask

initial begin
    for(integer i=0;i<131072;i++) preload(i,color(i));
    repeat(5) @(negedge clk);
    rst=0;
    scan(320,224,640,448,622,1);
    scan(360,240,720,480,622,1);
    scan(320,224,640,448,858,0);
    scan(384,224,384,224,858,0);
    scan(384,224,640,480,622,1);
    scan(384,224,640,480,858,0);
    feed=0;
    repeat (2200) @(negedge clk);
    // Same offset on a different page must miss the cache.
    read_first(0);
    read_first(1);
    // A frame gap must expire the cache even when the page address repeats.
    preload(0,16'h0ace);
    read_first(0);
    repeat(1100) @(negedge clk);
    preload(0,0);
    read_first(0);
    if (pixels!=320*224*8+360*240*4+384*224+640*480*2+4 || written!=produced || requests==0)
        $fatal(1,"Incomplete transfer");
    $display("PASS %0d pixels, %0d writes, %0d SPI reads, peak FIFO %0d",pixels,written,requests,peak);
    $finish;
end
endmodule
