/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_obj(
    input             rst, clk, pxl_cen,
    input      [ 8:0] hdump, vrender,
    input             flip,
    input             list_we,
    input      [ 9:0] list_addr,
    input      [ 7:0] list_data,
    output     [16:2] rom_addr,
    output            rom_cs,
    input             rom_ok,
    input      [31:0] rom_data,
    output     [ 7:0] pxl,
    output reg        late
);

localparam IDLE=2, PRIME=3, YPOS=4, XPOS=5, FLAGS=6, CODE=7, COLOR=0, ISSUE=1;

reg  [ 6:0] record;
reg  [ 2:0] slot;
reg  [ 7:0] line, ypos, xpos, attr, pattern;
reg  [ 3:0] pal;
wire [ 9:0] addr, code;
wire [ 8:0] x;
wire [ 7:0] entry, ysub;
wire [31:0] packed_data;
wire        start, busy, visible, draw, restart;

assign start   = pxl_cen && hdump==9'd320;
assign restart = rst || (start && busy);
assign addr    = list_we ? list_addr : {record,slot};
assign code    = {attr[7:6],pattern};
assign x       = {attr[0],xpos};
assign ysub    = line - ypos;
assign visible = attr[1] && ysub[7:4]==0 && (!attr[0] || xpos>8'd240);
assign draw    = slot==ISSUE && visible && !busy && !start;

generate
    genvar i;
    for (i=0;i<8;i=i+1) begin : nibble
        assign packed_data[4*i+:4] = rom_data[4*(i^1)+:4];
    end
endgenerate

always @(posedge clk) begin
    if (rst) begin
        slot   <= IDLE;
        late   <= 0;
        record <= 0;
    end else if (start) begin
        late   <= busy || slot!=IDLE;
        line   <= vrender[7:0] ^ {8{flip}};
        record <= 7'h20;
        slot   <= vrender>=9'd272 && vrender<9'd496 ? PRIME : IDLE;
    end else if (slot==ISSUE) begin
        if (!visible || !busy) begin
            slot   <= &record ? IDLE : PRIME;
            record <= record + 7'd1;
        end
    end else if (slot!=IDLE) begin
        slot <= slot + 3'd1;
        case (slot)
            YPOS:  ypos    <= entry;
            XPOS:  xpos    <= entry;
            FLAGS: attr    <= entry;
            CODE:  pattern <= entry;
            COLOR: pal     <= entry[3:0];
            default:;
        endcase
    end
end

jtframe_ram #(.AW(10)) u_list(
    .clk  ( clk       ),
    .cen  ( 1'b1      ),
    .addr ( addr      ),
    .data ( list_data ),
    .we   ( list_we   ),
    .q    ( entry     )
);

jtframe_objdraw #(
    .CW          ( 10    ),
    .HFIX        ( 0     ),
    .PACKED      ( 1     ),
    .LATCH       ( 1     ),
    .ALPHA       ( 8'hff ),
    .FLIP_OFFSET ( 256   )
) u_draw(
    .rst         ( restart     ),
    .clk         ( clk         ),
    .pxl_cen     ( pxl_cen     ),
    .hs          ( start       ),
    .flip        ( flip        ),
    .hdump       ( hdump       ),
    .draw        ( draw        ),
    .busy        ( busy        ),
    .code        ( code        ),
    .xpos        ( x           ),
    .ysub        ( ysub[3:0]   ),
    .hzoom       ( 6'd0        ),
    .hz_keep     ( 1'b0        ),
    .hflip       ( attr[4]     ),
    .vflip       ( attr[5]     ),
    .pal         ( pal         ),
    .rom_addr    ( rom_addr    ),
    .rom_cs      ( rom_cs      ),
    .rom_ok      ( rom_ok      ),
    .rom_data    ( packed_data ),
    .pxl         ( pxl         )
);

endmodule
