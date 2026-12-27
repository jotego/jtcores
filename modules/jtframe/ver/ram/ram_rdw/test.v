/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 11-12-2026 */

`timescale 1ns/1ps

module test;

localparam AW=4, DW=8;

reg           clk=0, cen=0, we=0;
reg  [DW-1:0] data=0;
reg  [AW-1:0] addr=0;
wire [DW-1:0] q_free, q_cen;

reg  [DW-1:0] model[0:(2**AW)-1];
reg  [DW-1:0] exp_free=0, exp_cen=0;
reg           valid=0;
integer       i, errors=0;

always #5 clk=~clk;

jtframe_ram #(.DW(DW),.AW(AW)) u_free(
    .clk    ( clk       ),
    .cen    ( cen       ),
    .data   ( data      ),
    .addr   ( addr      ),
    .we     ( we        ),
    .q      ( q_free    )
);

jtframe_ram #(.DW(DW),.AW(AW),.CEN_RD(1)) u_cen(
    .clk    ( clk       ),
    .cen    ( cen       ),
    .data   ( data      ),
    .addr   ( addr      ),
    .we     ( we        ),
    .q      ( q_cen     )
);

task cycle(input c, input w, input [AW-1:0] a, input [DW-1:0] d);
    begin
        cen  = c;
        we   = w;
        addr = a;
        data = d;
        if( c && w ) model[a] = d;
        exp_free = model[a];
        if( c ) begin
            exp_cen = model[a];
            valid   = 1;
        end
        @(negedge clk);
        if( q_free!==exp_free ) begin
            $display("free read: got %h, expected %h",q_free,exp_free);
            errors = errors+1;
        end
        if( valid && q_cen!==exp_cen ) begin
            $display("gated read: got %h, expected %h",q_cen,exp_cen);
            errors = errors+1;
        end
    end
endtask

initial begin
    @(negedge clk);
    for( i=0; i<2**AW; i=i+1 ) cycle(1,1,i[AW-1:0],i[DW-1:0]^8'ha5);
    for( i=0; i<2**AW; i=i+1 ) cycle(1,0,i[AW-1:0],8'h00);
    cycle(1,1,4'd3,8'h11);
    cycle(1,1,4'd3,8'h22);
    cycle(1,0,4'd3,8'h00);
    cycle(0,1,4'd7,8'h33);
    cycle(0,0,4'd7,8'h00);
    cycle(1,0,4'd7,8'h00);
    for( i=0; i<2000; i=i+1 )
        cycle($random,$random,$random,$random);
    if( errors!=0 ) begin
        $display("FAIL");
        $fatal(1);
    end
    $display("PASS");
    $finish;
end

endmodule
