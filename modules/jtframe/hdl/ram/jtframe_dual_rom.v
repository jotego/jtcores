// SPDX-License-Identifier: GPL-3.0-or-later

// Two synchronous reads from the same hex-initialized ROM.
module jtframe_dual_rom #(
    parameter DW=8, AW=8, SYNFILE=""
)(
    input               clk,
    input      [AW-1:0] addr0,
    input      [AW-1:0] addr1,
    output reg [DW-1:0] q0,
    output reg [DW-1:0] q1
);

// For small tables, distributed ROM could save block RAM at the cost of more LUTs.
(* rom_style = "block" *) reg [DW-1:0] mem[0:(2**AW)-1];

initial $readmemh(SYNFILE, mem);

always @(posedge clk) begin
    q0 <= mem[addr0];
    q1 <= mem[addr1];
end

endmodule
