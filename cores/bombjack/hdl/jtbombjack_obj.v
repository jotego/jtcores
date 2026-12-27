/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_obj(
    input             rst,
    input             clk,
    input             pxl_cen,
    input             HS,
    input      [ 8:0] hdump,
    input      [ 8:0] vrender,
    input             flip,
    input             flip_fix,
    input      [ 3:0] objlo,
    input      [ 3:0] objhi,

    output     [ 6:2] ord_addr,
    input      [31:0] ord_data,

    output     [14:2] rom_addr,
    output            rom_cs,
    input      [31:0] rom_data,
    input             rom_ok,

    output     [ 7:0] pxl
);

wire [ 7:0] code, attr, ypos, xpos, sum, vf;
wire [ 8:0] vlatch;
wire [ 5:0] scan_addr;
wire [ 4:0] row;
wire [12:0] draw_addr;
wire [ 3:0] pair;
wire        lo_le, hi_le, s, inzone, skip, step, cen,
            busy, draw, hcnt_nx;
reg  [ 7:0] dr_code;
reg  [ 8:0] dr_x;
reg  [ 3:0] dr_ysub, dr_pal;
reg         dr_hflip;

assign code     = ord_data[ 7: 0];
assign attr     = ord_data[15: 8];
assign ypos     = ord_data[23:16];
assign xpos     = ord_data[31:24];
assign ord_addr = ~scan_addr[5:1];
assign pair     = ord_addr[6:3];
assign lo_le    = pair <= objlo;
assign hi_le    = pair <= objhi;
assign s        = lo_le ^ hi_le;
assign skip     = ~|ord_addr[6:5] | (s & ord_addr[2]);
assign vf       = ((vlatch[7:0] - 8'd1) ^ {8{flip}}) - { 6'd0, flip & flip_fix, 1'b0 };
assign sum      = vf + ypos;
assign row      = (s ? sum[4:0] : {1'b0,sum[3:0]}) ^ {5{attr[7]}};
assign inzone   = s ? &sum[7:5] : &sum[7:4];
assign rom_addr = { draw_addr[12:5], draw_addr[3], draw_addr[4], draw_addr[2:0] };

always @(posedge clk) if( cen && step && !busy && !draw && inzone ) begin
    dr_code  <= s ? { code[5:0], row[4], ~hcnt_nx ^ attr[6] } : code;
    dr_x     <= { 1'b1, xpos + { 3'd0, ~hcnt_nx, 4'd1 } };
    dr_ysub  <= row[3:0];
    dr_pal   <= attr[3:0];
    dr_hflip <= ~attr[6];
end

jtframe_objscan #(.OBJW(5),.STW(1),.HREPW(1)) u_scan(
    .clk        ( clk       ),
    .cen        ( cen       ),
    .hs         ( HS        ),
    .blankn     ( 1'b1      ),
    .vrender    ( vrender   ),
    .vlatch     ( vlatch    ),

    .draw_step  ( step      ),
    .skip       ( skip      ),
    .inzone     ( inzone    ),

    .hsize      ( s         ),
    .hsub       (           ),
    .haddr      (           ),
    .hflip      ( 1'b0      ),
    .hcnt_nx    ( hcnt_nx   ),

    .dr_busy    ( busy      ),
    .dr_draw    ( draw      ),

    .addr       ( scan_addr ),
    .step       ( step      )
);

jtframe_objdraw #(
    .CW          ( 8      ),
    .PW          ( 8      ),
    .SWAPH       ( 1      ),
    .KEEP_OLD    ( 0      ),
    .FLIP_OFFSET ( 9'h102 )
) u_draw(
    .rst      ( rst       ),
    .clk      ( clk       ),
    .pxl_cen  ( pxl_cen   ),
    .hs       ( HS        ),
    .flip     ( flip      ),
    .hdump    ( hdump     ),
    .draw     ( draw      ),
    .busy     ( busy      ),
    .code     ( dr_code   ),
    .xpos     ( dr_x      ),
    .ysub     ( dr_ysub   ),
    .hzoom    ( 6'd0      ),
    .hz_keep  ( 1'b0      ),
    .hflip    ( dr_hflip  ),
    .vflip    ( 1'b0      ),
    .pal      ( dr_pal    ),
    .rom_addr ( draw_addr ),
    .rom_cs   ( rom_cs    ),
    .rom_ok   ( rom_ok    ),
    .rom_data ( rom_data  ),
    .pxl      ( pxl       )
);

endmodule
