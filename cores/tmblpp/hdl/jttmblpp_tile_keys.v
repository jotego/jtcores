/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_tile_keys(
    input             clk,
    input      [10:0] logical1, logical2,
    output reg [10:0] physical1, physical2,
    output reg [ 3:0] xor1, xor2,
    output reg [ 2:0] swap1, swap2
);

reg [10:0] addr_tab [0:2047];
reg [ 3:0] xor_tab  [0:2047];
reg [ 2:0] swap_tab [0:2047];

initial begin
    $readmemh("deco56_address.hex", addr_tab);
    $readmemh("deco56_xor.hex",     xor_tab);
    $readmemh("deco56_swap.hex",    swap_tab);
end

always @(posedge clk) begin
    physical1 <= addr_tab[logical1];
    swap1     <= swap_tab[logical1];
    xor1      <= xor_tab[physical1];
end

always @(posedge clk) begin
    physical2 <= addr_tab[logical2];
    swap2     <= swap_tab[logical2];
    xor2      <= xor_tab[physical2];
end

endmodule
