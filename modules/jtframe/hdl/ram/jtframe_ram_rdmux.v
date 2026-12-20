/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 18-3-2025 */

// read-only dual port for a single-port RAM
// output latency of two/three clocks: 1 from mux, 1 from RAM, 1 from data register
module jtframe_ram_rdmux #(parameter
    AW=10,
    DW=8
)(
    input               clk,

    // to RAM
    output     [AW-1:0] addr,
    input      [DW-1:0] data,

    // read ports
    input      [AW-1:0] addr_a,addr_b,
    input               cs_a,cs_b,
    output reg [DW-1:0] douta,doutb,
    output              ok_a,ok_b
);

reg a_sel=0, selected=0, valid=0;
reg [AW-1:0] issued_addr, response_addr;

assign addr = a_sel ? addr_a : addr_b;
assign ok_a = valid &&  a_sel && cs_a && response_addr == addr_a;
assign ok_b = valid && !a_sel && cs_b && response_addr == addr_b;

always @(posedge clk) begin
    a_sel         <= ~a_sel;
    selected      <= a_sel ? cs_a : cs_b;
    issued_addr   <= addr;
    response_addr <= issued_addr;
    valid         <= selected && (a_sel ? cs_b : cs_a);
    // a_sel inverted because of 1-tick latency from RAM
    if(~a_sel && cs_a) begin
        douta <= data;
    end
    if( a_sel && cs_b) begin
        doutb <= data;
    end
end

endmodule
