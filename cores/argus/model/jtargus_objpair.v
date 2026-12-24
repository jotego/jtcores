/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_objpair(
    input         rst, clk, cen,
    input         x0, fx, pos_clk, inhibit, keep, qualify,
    input  [ 3:0] px,
    input  [ 7:0] da, db,
    output [ 7:0] vl,
    output [ 1:0] drive, we
);

reg x0_l;
reg [7:0] qa, qb;
wire parity = x0 ^ fx;
wire opaque = px != 4'hf;

always @(posedge clk) begin
    if (rst) begin
        x0_l <= 0;
        qa   <= 0;
        qb   <= 0;
    end else if (cen) begin
        x0_l <= x0;
        if (x0 && !x0_l) begin
            qa <= da;
            qb <= db;
        end
    end
end

assign vl    = parity ? qa : qb;
assign drive = inhibit ? 2'b00 : (parity ? 2'b10 : 2'b01);
assign we    = pos_clk ? 2'b00 : !keep ? 2'b11 : (qualify && opaque ? drive : 2'b00);

endmodule
