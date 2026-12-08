/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

// DAB check: drives jtz8000_alu with the DAB operation for every vector of
// dab.hex ({flags, byte}) and prints the result. dab.py writes the vectors and
// compares the results with the refman table.
`timescale 1ns/1ps

module dab_tb;

`include "z8002_param.vh"
`include "z8002_dec.vh"

reg  [UCODE_DW-1:0] ucode_data;
reg  [13:0] vec[0:32767];
reg  [31:0] a;
reg  [ 5:0] fin;
wire [31:0] rslt;
wire [ 5:0] fl, flm;
integer     k, n;

`include "z8002_fields.vh"

initial begin
    for( k=0; k<32768; k=k+1 ) vec[k] = 14'h3fff;
    $readmemh("dab.hex", vec);
    // the alu field position comes from z8002_fields.vh (dab.py)
    ucode_data = 0;
    ucode_data[`ALU_POS+:ALU_W] = DAB_ALU;
    #1;
    if( alu_sel!=DAB_ALU ) begin $display("cannot set alu_sel"); $finish; end
    for( n=0; n<32768 && vec[n]!=14'h3fff; n=n+1 ) begin
        {fin, a} = {vec[n][13:8], 24'd0, vec[n][7:0]};
        #1 $display("%02X %0d", rslt[7:0], fl[5]);
    end
    $finish;
end

jtz8000_alu #(.DW(UCODE_DW)) uut(
    .rst        ( 1'b0      ),
    .clk        ( 1'b0      ),
    .step       ( 1'b0      ),
    .ucode_data ( ucode_data),
    .byte_op    ( 1'b1      ),
    .long_op    ( 1'b0      ),
    .a          ( a         ),
    .b          ( 32'd0     ),
    .fin        ( fin       ),
    .shneg      ( 1'b0      ),
    .shz        ( 1'b0      ),
    .rslt       ( rslt      ),
    .fl         ( fl        ),
    .flm        ( flm       ),
    .dvovf      (           )
);

endmodule
