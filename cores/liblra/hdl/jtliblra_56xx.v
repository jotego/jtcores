/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_56xx(
    input             rst, clk, run, we,
    input      [ 3:0] addr, din,
    input      [15:0] pins,
    output     [ 3:0] dout,
    output reg        out0
);

reg [3:0] ram[0:15];
reg [6:0] sum;
integer n;
always @* begin
    sum = 0;
    for( n=9; n<16; n=n+1 ) sum = sum+{3'b0,ram[n]};
end
assign dout = ram[addr];

integer i;
always @(posedge clk) begin
    if( rst ) begin
        for( i=0; i<16; i=i+1 ) ram[i] <= 0;
        out0 <= 0;
    end else begin
        if( run ) case( ram[8] )
            1: begin
                {ram[3],ram[2],ram[1],ram[0]} <= ~pins;
                out0 <= ram[9][0];
            end
            7: begin
                ram[2] <= 4'he;
                ram[7] <= 4'h6;
            end
            8: {ram[0],ram[1]} <= {1'b0,sum};
            9: begin
                for( i=0; i<4; i=i+1 )
                    {ram[2*i+1],ram[2*i]} <= {2{~pins[i*4+:4]}};
                out0 <= 1;
            end
            default:;
        endcase
        if( we ) ram[addr] <= din;
    end
end

endmodule
