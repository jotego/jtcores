/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_obj(
    input                rst, clk, pxl_cen, start, lhbl,
    input        [ 7:0]  x, next_y,
    input                flipx, flipy,
    output       [ 7:0]  ram_addr,
    input        [ 7:0]  ram_data,
    output reg   [ 2:0]  color1, color2,
    output       [13:1]  rom_addr,
    output               rom_cs,
    input        [15:0]  rom_data,
    input                rom_ok,
    output       [ 4:0]  pxl
);

reg  [ 1:0] color_step;
reg         fx, fy;
reg  [ 7:0] dst_x;

wire [ 8:0] scan_y;
wire [ 7:0] scan_addr;
wire [ 1:0] scan_step;
wire        scan_cen, scan_draw;
wire        skip = scan_addr[7:6]==2'b11 || scan_y<9'd16 || scan_y>=9'd240;
wire [ 8:0] sy = 9'd241-{1'b0,ram_data};
wire [ 8:0] sx = {1'b0,ram_data};
wire [ 8:0] top = fy ? 9'd242-sy : sy;
reg  [ 8:0] scan_row, scan_x;
reg  [ 7:0] scan_code;
reg  [ 4:0] scan_attr;
reg         scan_ready, pending;
wire        scan_busy = !scan_ready || pending || start;

reg         draw, draw_valid, draw_hflip;
reg  [ 8:0] draw_x;
reg  [ 7:0] draw_code;
reg  [ 3:0] draw_row;
reg  [ 2:0] draw_pal;
wire        draw_busy, buf_we;
wire [ 8:0] buf_addr;
wire [ 4:0] buf_data;
wire [14:2] draw_addr;

assign ram_addr = start            ? 8'h0b :
                  color_step==2'd1 ? 8'h01 : scan_addr+8'h40;
assign rom_addr = {draw_addr[14:7],draw_addr[5],draw_addr[6],draw_addr[4:2]};

always @(posedge clk) begin
    if( pxl_cen ) dst_x <= x;
    draw <= 0;
    if( rst ) begin
        color_step <= 0;
        scan_ready <= 0;
        pending    <= 0;
        draw_valid <= 0;
    end else if( start ) begin
        color_step <= 2'd1;
        scan_ready <= 0;
        pending    <= 0;
        draw_valid <= 0;
        fx         <= flipx;
        fy         <= flipy;
    end else begin
        if( color_step!=0 ) color_step <= color_step+1'd1;
        if( color_step==2'd1 ) color1 <= ram_data[2:0];
        if( color_step==2'd2 ) color2 <= ram_data[2:0];
        if( color_step==2'd3 ) scan_ready <= 1;

        if( scan_cen && !scan_busy && !skip ) case( scan_step )
            2'd0: scan_row  <= scan_y-top;
            2'd1: scan_code <= ram_data;
            2'd2: scan_attr <= ram_data[4:0];
            2'd3: scan_x    <= fx ? 9'd240-sx : sx;
        endcase

        if( scan_ready && scan_draw && !scan_cen ) pending <= 1;
        if( pending && !draw_busy && !draw ) begin
            pending    <= 0;
            draw       <= 1;
            draw_valid <= 1;
            draw_x     <= scan_x;
            draw_code  <= {scan_attr[4:3],scan_code[5:0]};
            draw_row   <= scan_row[3:0] ^ {4{scan_code[7] ^ fy}};
            draw_pal   <= scan_attr[2:0];
            draw_hflip <= !(scan_code[6] ^ fx);
        end
    end
end

jtframe_objscan #(
    .OBJW  ( 6 ),
    .STW   ( 2 ),
    .HREPW ( 1 )
) u_scan(
    .clk       ( clk                      ),
    .hs        ( color_step[1]            ),
    .blankn    ( !rst                     ),
    .vrender   ( {1'b0,next_y}            ),
    .vlatch    ( scan_y                   ),
    .cen       ( scan_cen                 ),
    .draw_step ( scan_step==2'd3 && !skip ),
    .skip      ( skip                     ),
    .inzone    ( scan_row<9'd16           ),
    .hsize     ( 1'b0                     ),
    .haddr     (                          ),
    .hsub      (                          ),
    .hcnt_nx   (                          ),
    .hflip     ( 1'b0                     ),
    .dr_busy   ( scan_busy                ),
    .dr_draw   ( scan_draw                ),
    .addr      ( scan_addr                ),
    .step      ( scan_step                )
);

jtframe_draw #(
    .AW    ( 9 ),
    .CW    ( 8 ),
    .PW    ( 5 ),
    .SWAPH ( 1 ),
    .BPP   ( 2 )
) u_draw(
    .rst      ( rst                            ),
    .clk      ( clk                            ),
    .draw     ( draw                           ),
    .busy     ( draw_busy                      ),
    .code     ( draw_code                      ),
    .xpos     ( draw_x                         ),
    .ysub     ( draw_row                       ),
    .trunc    ( 2'd0                           ),
    .hzoom    ( 6'd0                           ),
    .hz_keep  ( 1'b0                           ),
    .hflip    ( draw_hflip                     ),
    .vflip    ( 1'b0                           ),
    .pal      ( draw_pal                       ),
    .rom_addr ( draw_addr                      ),
    .rom_cs   ( rom_cs                         ),
    .rom_ok   ( rom_ok                         ),
    .rom_data ( {rom_data[7:0],rom_data[15:8]} ),
    .buf_addr ( buf_addr                       ),
    .buf_we   ( buf_we                         ),
    .buf_din  ( buf_data                       )
);

jtframe_obj_buffer #(
    .AW     ( 8 ),
    .DW     ( 5 ),
    .ALPHAW ( 2 ),
    .ALPHA  ( 0 )
) u_line(
    .clk     ( clk                                            ),
    .LHBL    ( !start                                         ),
    .flip    ( 1'b0                                           ),
    .wr_data ( buf_data                                       ),
    .wr_addr ( buf_addr[7:0]                                  ),
    .we      ( draw_valid && buf_we && !buf_addr[8] && !start ),
    .rd_addr ( dst_x                                          ),
    .rd      ( pxl_cen && lhbl                                ),
    .rd_data ( pxl                                            )
);

endmodule
