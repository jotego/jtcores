/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtcps3_gfxbus(
    input               rst,
    input               clk,

    input               cpu_rd,
    input       [25:2]  cpu_addr,
    output              cpu_ok,

    input               pal_rd,
    input       [25:2]  pal_addr,
    output              pal_ok,

    input               char_rd,
    input       [25:2]  char_addr,
    output              char_ok,

    output              gfx_rd,
    output reg  [25:2]  gfx_addr,
    input               gfx_ok
);

localparam [1:0] NONE=2'd0, CPU=2'd1, PAL=2'd2, CHAR=2'd3;

reg  [1:0] owner, sel;
reg        char_l;
wire       char_req = char_rd | char_l;
wire       idle     = owner==NONE && !gfx_ok;

assign cpu_ok  = owner==CPU  && gfx_ok;
assign pal_ok  = owner==PAL  && gfx_ok;
assign char_ok = owner==CHAR && gfx_ok;
assign gfx_rd  = sel==CPU ? cpu_rd : sel==PAL ? pal_rd : sel==CHAR & char_req;

always @* begin
    sel = owner;
    if( idle ) sel = cpu_rd   ? CPU  :
                     pal_rd   ? PAL  :
                     char_req ? CHAR : NONE;
    case( sel )
        CPU:     gfx_addr = cpu_addr;
        PAL:     gfx_addr = pal_addr;
        default: gfx_addr = char_addr;
    endcase
end

always @(posedge clk) begin
    if( rst ) begin
        owner  <= NONE;
        char_l <= 0;
    end else begin
        char_l <= char_req && sel!=CHAR;
        if( idle )
            owner <= sel;
        else if( gfx_ok )
            owner <= NONE;
    end
end

endmodule
