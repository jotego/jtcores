// SPDX-License-Identifier: GPL-3.0-or-later
// Rev 4 display SRAM, clocked by the active LCD/HDMI pixel clock.
// The framework supplies the already scaled (and, on LCD, rotated) address.
// A repeated scanline comes from one local row, leaving the bus free to write.
module jtframe_gamebub_fb #(parameter BITS=12) (
    input  wire clk, rst,
    input  wire display,
    input  wire [17:0] address,
    output wire [BITS-1:0] pixel,
    // First-word-fall-through pixel queue
    input  wire valid,
    output wire pop,
    input  wire [17:0] waddr,
    input  wire [BITS-1:0] wdata,
    // One outstanding SPI read
    input  wire host,
    input  wire [17:0] haddr,
    output wire [BITS-1:0] hdata,
    output reg  hdone,
    output wire sram_ceN,
    output reg  sram_weN, sram_oeN, sram_dataDir,
    output wire [1:0] sram_writeMaskN,
    output reg  [17:0] sram_address,
    output reg  [15:0] sram_dataOut,
    input  wire [15:0] sram_dataIn
);

reg active1, active2, replay1, replay2, cached;
reg [17:0] first, addr1, addr2;
reg [9:0] x1, x2;
wire start = display && !active1;

// Two clocks of lookahead leave time to finish a write and turn the bus
// around before the first read. Include the page bit in the line tag.
always @(posedge clk) begin
    active1 <= !rst && display;
    active2 <= !rst && active1;
    addr1 <= address;
    addr2 <= addr1;
    x1 <= start ? 10'd0 : x1 + 1'd1;
    x2 <= x1;
    replay2 <= replay1;
    if (rst) begin
        cached <= 0;
        replay1 <= 0;
    end else if (start) begin
        replay1 <= cached && first == address;
        first <= address;
        cached <= 1;
    end else if (&x1) begin
        // Both displays start the next line within 1024 clocks. Expire
        // the row across a longer pause even if the page address repeats.
        cached <= 0;
    end
end

reg writing, fetching, scan, replay;
reg [17:0] previous;
wire fetch = active2 && !replay2;
wire read_pixel = fetch && (!fetching || addr2 != previous);
wire read_host = host && !hdone && !sram_dataDir && !read_pixel;
assign hdata = sram_dataIn[BITS-1:0];
assign sram_ceN = rst;
assign sram_writeMaskN = 2'b00;

// WE is low between two falling edges. Address and data are valid half
// a clock before and after the strobe. Never drive immediately after OE.
assign pop = valid && !rst && !writing && sram_oeN && !host &&
             !fetch && !(active1 && !replay1) && !start;
always @(negedge clk) sram_weN <= rst || !writing;
always @(posedge clk) begin
    writing <= pop;
    fetching <= fetch;
    previous <= addr2;
    hdone <= !rst && read_host;
    scan <= !rst && read_pixel;
    sram_oeN <= rst || !(read_pixel || read_host);
    sram_dataDir <= !rst && (pop || writing);
    if (pop) begin
        sram_address <= waddr;
        sram_dataOut <= {{(16-BITS){1'b0}}, wdata};
    end else if (read_pixel || read_host) begin
        sram_address <= read_pixel ? addr2 : haddr;
    end
end

// The fourth stage samples the pins or reads the cached row. Repeated
// pixels retain the last sample, which also leaves slots for SPI reads.
reg [BITS-1:0] row [0:1023];
reg [BITS-1:0] sample, row_pixel;
reg [9:0] x3, x4;
reg replay3, fill3, fill4;
always @(posedge clk) begin
    x3 <= x2;
    x4 <= x3;
    replay3 <= active2 && replay2;
    replay <= replay3;
    fill3 <= !rst && fetch;
    fill4 <= !rst && fill3;
    if (scan) sample <= sram_dataIn[BITS-1:0];
    if (fill4) row[x4] <= sample;
    row_pixel <= row[x3];
end
assign pixel = replay ? row_pixel : sample;
endmodule
