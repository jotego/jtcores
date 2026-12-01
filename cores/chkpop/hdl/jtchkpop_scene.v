/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_scene(
    input                clk, rst,
    output       [ 7:0]  gfxmode,
    output               loading,
    output       [14:1]  bmap_addr,
    output reg           bmap_cs,
    output               bmap_we,
    output       [15:0]  bmap_din,
    output       [ 1:0]  bmap_dsn,
    input                bmap_ok
);

reg  [14:0] index;
reg  [ 7:0] bitmap [0:32767];
wire [12:0] offset = index[12:0];

assign loading   = !index[14];
assign bmap_addr = {offset,index[13]};
assign bmap_we   = bmap_cs;
assign bmap_din  = {bitmap[{index[13],1'b1,offset}],bitmap[{index[13],1'b0,offset}]};
assign bmap_dsn  = 2'b00;

integer file, count;
initial begin
    file = $fopen("bitmap.bin","rb");
    if( file==0 ) $fatal(1,"Missing bitmap.bin");
    count = $fread(bitmap,file);
    $fclose(file);
    if( count!=32768 ) $fatal(1,"Invalid bitmap.bin size: %0d",count);
end

always @(posedge clk) begin
    if( rst ) begin
        index   <= 0;
        bmap_cs <= 0;
    end else if( bmap_cs && bmap_ok ) begin
        index   <= index+1'd1;
        bmap_cs <= 0;
    end else if( !bmap_cs && loading ) bmap_cs <= 1;
end

jtchkpop_scene_mmr #(
    .SIMFILE ( "mmr.bin" )
) u_mmr(
    .rst        ( rst     ),
    .clk        ( clk     ),
    .cs         ( 1'b0    ),
    .addr       ( 2'd0    ),
    .rnw        ( 1'b1    ),
    .din        ( 8'd0    ),
    .gfxmode    ( gfxmode ),
    .ioctl_addr ( 2'd0    ),
    .ioctl_din  (         ),
    .debug_bus  ( 8'd0    ),
    .st_dout    (         )
);

endmodule
