/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

`timescale 1ns/1ps

module test;

reg clk = 0;
always #5 clk = ~clk;

reg         rst = 1;
reg  [ 2:0] divider = 0;
wire        pxl_cen = !rst && divider == 3'd7;
reg  [15:1] cpu_addr;
reg  [15:0] cpu_din;
reg  [ 1:0] cpu_we = 0;
wire [15:0] cpu_dout;
wire [15:2] work_addr, raster_addr;
wire [31:0] work_din, work_dout, raster_data;
wire [ 3:0] work_we;

wire [15:2] tile0ram_addr, tile1ram_addr;
wire [17:2] tile0_addr, tile1_addr, tilefg_addr, tilebg_addr;
wire        tile0_cs, tile1_cs, tilefg_cs, tilebg_cs, LHBL, LVBL;
reg  [31:0] tile0ram_data, tile1ram_data;
reg  [ 2:0] tile0_ready = 0;
reg  [ 4:0] tile1_ready = 0;
reg  [ 5:0] tilefg_ready = 0;
reg  [ 3:0] tilebg_ready = 0;
wire [11:2] desc_addr;
wire [15:2] map_addr;
wire [20:3] obj_addr;
wire        obj_cs;
reg  [31:0] desc_data, map_data;
reg  [ 4:0] obj_ready = 0;
reg  [63:0] obj_data;
wire [13:1] palette_addr;
wire [ 4:0] red, green, blue;
reg  [ 1:0] chip_flip = 0;
reg  [31:0] fg_data;
integer entry;

always @(posedge clk) begin
    divider <= divider + 3'd1;
    tile0_ready <= {tile0_ready[1:0], tile0_cs};
    tile1_ready <= {tile1_ready[3:0], tile1_cs};
    tilefg_ready <= {tilefg_ready[4:0], tilefg_cs};
    tilebg_ready <= {tilebg_ready[2:0], tilebg_cs};
    obj_ready    <= {obj_ready[3:0], obj_cs};
    case (tile0ram_addr)
        14'h1005: tile0ram_data <= 32'h0001_0000;
        14'h1079: tile0ram_data <= 32'h0000_0001;
        14'h181f: tile0ram_data <= 32'h0103_0000;
        14'h1800: tile0ram_data <= 32'h0000_0004;
        14'h0f7f: tile0ram_data <= 32'he005_c155;
        14'h0740: tile0ram_data <= 32'h0006_00aa;
        default:  tile0ram_data <= tile0ram_addr[14] ? 32'd0 :
                                   tile0ram_addr[15] ? 32'h0001_0011 : 32'h0003_0130;
    endcase
    case (tile1ram_addr)
        14'h3006: tile1ram_data <= 32'h0008_0000;
        14'h381f: tile1ram_data <= 32'h0002_0000;
        14'h3800: tile1ram_data <= 32'h0000_0001;
        default:  tile1ram_data <= tile1ram_addr[14] ? 32'd0 :
                                   tile1ram_addr[15] ? 32'h0004_0040 : 32'h0002_0020;
    endcase
    case (desc_addr)
        10'd0, 10'd2: desc_data <= 32'h007f_fe0d;
        10'd1: desc_data <= 32'h0500_8008;
        10'd3: desc_data <= 32'h0600_0008;
        10'd4: desc_data <= 32'h801f_fe0d;
        10'd5: desc_data <= 32'h0701_4050;
        default: desc_data <= 32'h0000_0180;
    endcase
    case (map_addr)
        14'd0:   map_data <= 32'h0002_0001;
        14'd127: map_data <= 32'h0003_8000;
        default: map_data <= 32'h8000_8000;
    endcase
end

always @* begin
    case (tilefg_addr[17:5])
        13'd3: fg_data = 32'h0000_3000;
        13'd5: fg_data = tilefg_addr[4:2] == 3'd0 ? 32'h0000_00a0 : 32'd0;
        13'd6: fg_data = tilefg_addr[4:2] == 3'd6 ? 32'h0000_00b0 : 32'd0;
        default: fg_data = 0;
    endcase
    case (obj_addr[20:6])
        15'd1: obj_data = 64'h0000_0000_0000_00ff;
        15'd2: obj_data = 64'h0000_0000_ffff_0000;
        15'd3: obj_data = obj_addr[5:3] == 3'd7 ? 64'h0000_0000_0000_00ff : 64'd0;
        default: obj_data = 0;
    endcase
end

jttopspe_workram u_bus(
    .cpu_addr ( cpu_addr  ),
    .cpu_din  ( cpu_din   ),
    .cpu_we   ( cpu_we    ),
    .cpu_dout ( cpu_dout  ),
    .ram_addr ( work_addr ),
    .ram_din  ( work_din  ),
    .ram_we   ( work_we   ),
    .ram_dout ( work_dout )
);

jtframe_dual_ram32 #(
    .AW ( 16 )
) u_ram(
    .clk0  ( clk         ),
    .data0 ( work_din    ),
    .addr0 ( work_addr   ),
    .we0   ( work_we     ),
    .q0    ( work_dout   ),
    .clk1  ( clk         ),
    .data1 ( 32'd0       ),
    .addr1 ( raster_addr ),
    .we1   ( 4'd0        ),
    .q1    ( raster_data )
);

jttopspe_video u_video(
    .rst           ( rst                                                ),
    .clk           ( clk                                                ),
    .pxl_cen       ( pxl_cen                                            ),
    .chip_flip     ( chip_flip                                          ),
    .road0_x       ( 9'd16                                              ),
    .road0_y       ( 9'd0                                               ),
    .road1_x       ( 9'd16                                              ),
    .road1_y       ( 9'd1                                               ),
    .fg_x          ( 9'd16                                              ),
    .fg_y          ( 9'd0                                               ),
    .bg_x          ( 9'd16                                              ),
    .bg_y          ( 9'd0                                               ),
    .raster_addr   ( raster_addr                                        ),
    .raster_data   ( raster_data                                        ),
    .palette_addr  ( palette_addr                                       ),
    .palette_data  ( {3'd0, palette_addr}                               ),
    .tile0ram_addr ( tile0ram_addr                                      ),
    .tile0ram_data ( tile0ram_data                                      ),
    .tile0_addr    ( tile0_addr                                         ),
    .tile0_cs      ( tile0_cs                                           ),
    .tile0_data    ( tile0_addr[17:5] == 13'd1 ? 32'h6705_1240 : 32'd0  ),
    .tile0_ok      ( tile0_ready[2]                                     ),
    .tile1ram_addr ( tile1ram_addr                                      ),
    .tile1ram_data ( tile1ram_data                                      ),
    .tile1_addr    ( tile1_addr                                         ),
    .tile1_cs      ( tile1_cs                                           ),
    .tile1_data    ( tile1_addr[17:5] == 13'd2 ? 32'h4404_4444 : 32'd0  ),
    .tile1_ok      ( tile1_ready[4]                                     ),
    .tilefg_addr   ( tilefg_addr                                        ),
    .tilefg_cs     ( tilefg_cs                                          ),
    .tilefg_data   ( fg_data                                            ),
    .tilefg_ok     ( tilefg_ready[5]                                    ),
    .tilebg_addr   ( tilebg_addr                                        ),
    .tilebg_cs     ( tilebg_cs                                          ),
    .tilebg_data   ( chip_flip[0] ? {8{1'b0,tilebg_addr[4:2]}} : 32'd0  ),
    .tilebg_ok     ( tilebg_ready[3] && tilebg_addr[17:5] == 13'd4      ),
    .desc_addr     ( desc_addr                                         ),
    .desc_data     ( desc_data                                         ),
    .map_addr      ( map_addr                                          ),
    .map_data      ( map_data                                          ),
    .obj_addr      ( obj_addr                                          ),
    .obj_cs        ( obj_cs                                            ),
    .obj_data      ( obj_data                                          ),
    .obj_ok        ( obj_ready[4]                                      ),
    .HS            (                                                    ),
    .VS            (                                                    ),
    .LHBL          ( LHBL                                               ),
    .LVBL          ( LVBL                                               ),
    .red           ( red                                                ),
    .green         ( green                                              ),
    .blue          ( blue                                               )
);

task write_word(input [15:0] addr, input [15:0] data, input [1:0] we);
    begin
        @(negedge clk);
        cpu_addr = addr[15:1];
        cpu_din  = data;
        cpu_we   = we;
        @(negedge clk);
        cpu_we   = 0;
    end
endtask

task check_sprite(input [8:0] x, input [12:0] expected);
    begin
        wait (u_video.u_vtimer.vdump == 9'd16 && u_video.hdump == x);
        repeat (6) @(negedge clk);
        if (palette_addr !== expected)
            $fatal(1, "sprite mix at x=%0d got %04x expected %04x", x, palette_addr, expected);
    end
endtask

task check_word(input [15:0] addr, input [15:0] expected);
    begin
        @(negedge clk);
        cpu_addr = addr[15:1];
        @(negedge clk);
        if (cpu_dout !== expected)
            $fatal(1, "CPU address %04x got %04x expected %04x", addr, cpu_dout, expected);
    end
endtask

task check_pixels(input [8:0] line, input [31:0] colors,
                  input [12:0] front, input [12:0] back, input [12:0] last);
    begin
        wait (u_video.u_vtimer.vdump == line && u_video.hdump == 0);
        repeat (3) @(negedge clk);
        if (!LHBL || !LVBL || u_video.road_color !== colors)
            $fatal(1, "line %0d got color pair %08x expected %08x", line, u_video.road_color, colors);
        if (palette_addr !== front || {blue, green, red} !== {2'd0, front})
            $fatal(1, "line %0d front pixel got %04x expected %04x", line, palette_addr, front);
        wait (u_video.hdump == 1);
        repeat (3) @(negedge clk);
        if (palette_addr !== back || {blue, green, red} !== {2'd0, back})
            $fatal(1, "line %0d back pixel got %04x expected %04x", line, palette_addr, back);
        wait (u_video.hdump == 9'd2);
        repeat (3) @(negedge clk);
        if (palette_addr !== 13'h1303)
            $fatal(1, "line %0d foreground did not cover the roads", line);
        wait (u_video.hdump == 9'd4);
        repeat (3) @(negedge clk);
        if (palette_addr !== 13'h400)
            $fatal(1, "line %0d lost the opaque background's pen zero", line);
        wait (u_video.hdump == 9'd319);
        repeat (3) @(negedge clk);
        if (!LHBL || palette_addr !== last)
            $fatal(1, "line %0d rightmost pixel got %04x expected %04x", line, palette_addr, last);
        wait (u_video.hdump == 9'd320);
        @(negedge clk);
        if (LHBL || {red, green, blue} !== 15'd0)
            $fatal(1, "line %0d remained active past pixel 319", line);
    end
endtask

initial begin
    for (entry = 0; entry < 256; entry = entry + 1) begin
        write_word(16'h0000 + {entry[7:0], 1'b0}, 16'h3100 | {8'd0, entry[7:0]}, 2'b11);
        write_word(16'h0200 + {entry[7:0], 1'b0}, 16'h7200 | {8'd0, entry[7:0]}, 2'b11);
    end
    write_word(16'h0400, 16'hfeed, 2'b11);
    write_word(16'h0402, 16'habcd, 2'b11);
    write_word(16'hfffe, 16'hface, 2'b11);
    for (entry = 0; entry < 256; entry = entry + 1) begin
        check_word(16'h0000 + {entry[7:0], 1'b0}, 16'h3100 | {8'd0, entry[7:0]});
        check_word(16'h0200 + {entry[7:0], 1'b0}, 16'h7200 | {8'd0, entry[7:0]});
    end
    check_word(16'h0400, 16'hfeed);
    check_word(16'h0402, 16'habcd);
    check_word(16'hfffe, 16'hface);

    write_word(16'h001c, 16'hca00, 2'b10);
    write_word(16'h001c, 16'h0000, 2'b01);
    write_word(16'h021c, 16'h0000, 2'b10);
    write_word(16'h021c, 16'h0010, 2'b01);
    check_word(16'h001c, 16'hca00);
    check_word(16'h021c, 16'h0010);

    write_word(16'h001e, 16'h0010, 2'b11);
    write_word(16'h021e, 16'h0000, 2'b11);
    write_word(16'h0020, 16'hffe0, 2'b11);
    write_word(16'h0220, 16'hffe0, 2'b11);
    @(negedge clk);
    rst = 0;

    fork
        check_pixels(9'd16, 32'h0010_ca00, 13'h119, 13'h204, 13'h117);
        begin
            check_sprite(9'd8,  13'h119);
            check_sprite(9'd10, 13'h1303);
            check_sprite(9'd12, 13'h058);
            check_sprite(9'd20, 13'h400);
            check_sprite(9'd28, 13'h054);
            check_sprite(9'd80, 13'h119);
            check_sprite(9'd83, 13'h078);
        end
        begin
            wait (u_video.u_vtimer.vdump == 9'd16 && u_video.hdump == 9'd2);
            write_word(16'h021c, 16'hffe0, 2'b11);
            if (u_video.road_color !== 32'h0010_ca00)
                $fatal(1, "CPU write changed the active road color");
        end
    join
    check_pixels(9'd17, 32'h0000_0010, 13'h114, 13'h209, 13'h117);
    check_pixels(9'd18, 32'hffe0_ffe0, 13'h11e, 13'h20e, 13'h121);
    wait (u_video.u_vtimer.vdump == 9'd19 && u_video.hdump == 9'd2);
    repeat (3) @(negedge clk);
    if (u_video.fg_pixel !== 13'h1300) $fatal(1, "Foreground row scroll did not move the tile");
    wait (u_video.hdump == 9'd3);
    repeat (3) @(negedge clk);
    if (palette_addr !== 13'h1303) $fatal(1, "Foreground lost its row scroll or palette bit 8");
    chip_flip = 2'b01;
    wait (u_video.u_vtimer.vdump == 9'd21 && u_video.hdump == 0);
    repeat (3) @(negedge clk);
    if (u_video.bg_pixel !== 13'h403) $fatal(1, "Second chip lost layer 1 row/column scroll");
    wait (u_video.hdump == 9'd8);
    repeat (3) @(negedge clk);
    if (u_video.bg_pixel !== 13'h404) $fatal(1, "Second chip failed column wrap");
    wait (u_video.hdump == 9'd318);
    repeat (3) @(negedge clk);
    if (u_video.fg_pixel !== 13'h0aab) $fatal(1, "Flipped even column or tile row mismatch");
    wait (u_video.hdump == 9'd319);
    repeat (3) @(negedge clk);
    if (u_video.fg_pixel !== 13'h155a) $fatal(1, "Flipped odd column, code mask or tile flip mismatch");
    $display("PASS");
    $finish;
end

initial begin
    #2000000;
    $fatal(1, "Timed out waiting for road pixels");
end

endmodule
