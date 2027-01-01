/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

module jtcps15_filter #(
`ifdef CPS_QSOUND_SHIFT
    parameter SHIFT=1
`else
    parameter SHIFT=0
`endif
)(
    input                     rst,
    input                     clk,
    input                     amp,
    input      signed [15:0]  lin, rin,
    output reg signed [15:0]  lout, rout
);

localparam [2:0] PCB=3, CAB=6;

reg  [ 7:0] count;
reg  [ 3:0] step;
reg  [ 2:0] stage;
reg         right, first, enabled, busy;
wire [31:0] history, data;
reg  [31:0] wr_data, x1, y1;
reg  signed [31:0] x, operand, coeff;
reg  signed [63:0] product, acc;
reg  signed [15:0] left, held_r, line;
wire [ 6:0] addr;
wire [31:0] result, rounded;
wire [15:0] clipped;

assign data    = first ? 32'd0 : history;
assign addr    = {right,stage,step[2:0]};
assign result  = acc[61:30];
assign rounded = result + 32'd2048;
assign clipped = (&rounded[31:27] || ~|rounded[31:27]) ?
                 rounded[27:12] : {rounded[31],{15{~rounded[31]}}};

always @* begin
    case(step)
        8: wr_data = {2'd0,acc[29:0]};
        9: wr_data = x;
       10: wr_data = x1;
       11: wr_data = result;
      default: wr_data = y1;
    endcase
end

always @(posedge clk) begin
    if( step==2 ) x1 <= data;
    if( step==4 ) y1 <= data;
    operand <= step==1 ? x : $signed(data);
    case({stage,step[2:0]})
        6'o01: coeff <= 32'h023b8cec;
        6'o02: coeff <= 32'h047719d8;
        6'o03: coeff <= 32'h023b8cec;
        6'o04: coeff <= 32'h5b335d6e;
        6'o05: coeff <= 32'hdbde6ee2;
        6'o11: coeff <= 32'h3fff5d7e;
        6'o12: coeff <= 32'hc000a282;
        6'o14: coeff <= 32'h3ffebafc;
        6'o21: coeff <= 32'h3fff99e2;
        6'o22: coeff <= 32'hc000661e;
        6'o24: coeff <= 32'h3fff33c4;
        6'o31: coeff <= 32'h3fffa35a;
        6'o32: coeff <= 32'hc0005ca6;
        6'o34: coeff <= 32'h3fff46b5;
        6'o41: coeff <= 32'h3ffd2fca;
        6'o42: coeff <= 32'hc002d036;
        6'o44: coeff <= 32'h3ffa5f94;
        6'o51: coeff <= 32'h4012eb4d;
        6'o52: coeff <= 32'h804bc3a0;
        6'o53: coeff <= 32'h3fa1677f;
        6'o54: coeff <= 32'h7fb43c60;
        6'o55: coeff <= 32'hc04bad34;
        6'o61: coeff <= 32'h3f9068ef;
        6'o62: coeff <= 32'h81be0ee5;
        6'o63: coeff <= 32'h3eb3e91f;
        6'o64: coeff <= 32'h7e420d74;
        6'o65: coeff <= 32'hc1bbca4b;
        default: coeff <= 0;
    endcase
    product <= operand * coeff;
    if( step==1 ) acc <= {34'd0,data[29:0]};
    if( step>=3 && step<=7 ) acc <= acc + product;
end

always @(posedge clk) begin
    if( rst ) begin
        count <= 0;
        step  <= 0;
        stage <= 0;
        first <= 1;
        busy  <= 0;
        right <= 0;
        lout  <= 0;
        rout  <= 0;
    end else begin
        count <= count==249 ? 8'd0 : count+1'd1;
        if( count==0 ) begin
            x       <= {{4{lin[15]}},lin,12'd0};
            held_r  <= rin;
            enabled <= amp;
            busy    <= 1;
        end
        if( busy ) begin
            step <= step+1'd1;
            if( step==13 ) begin
                step  <= 0;
                stage <= stage==CAB ? 3'd0 : stage+1'd1;
                x     <= result;
                if( stage==CAB ) begin
                    right <= ~right;
                    x     <= {{4{held_r[15]}},held_r,12'd0};
                    if( right ) begin
                        first <= 0;
                        busy  <= 0;
                        lout  <= left;
                        rout  <= enabled ? clipped : line;
                    end else begin
                        left <= enabled ? clipped : line;
                    end
                end
                if( stage==PCB ) line <= clipped;
            end
        end
    end
end

generate
    if( SHIFT!=0 ) begin : g_shift
        reg [511:0] prev, older;
        reg [419:0] residue;
        reg [31:0] tap;

        always @* begin
            case(step)
                1: tap = {2'd0,residue[29:0]};
                2: tap = prev[31:0];
                3: tap = older[31:0];
                4: tap = prev[63:32];
                default: tap = older[63:32];
            endcase
        end

        assign history = tap;

        always @(posedge clk) begin
            if( busy && (step==13 || (step==12 && stage==CAB)) ) begin
                prev  <= {step==13 && stage==CAB ? result : x,prev[511:32]};
                older <= {first ? 32'd0 : prev[31:0],older[511:32]};
            end
            if( busy && step==13 ) residue <= {acc[29:0],residue[419:30]};
        end
    end else begin : g_ram
        jtframe_ram #(.AW(7),.DW(32)) u_history(
            .clk    ( clk                 ),
            .cen    ( busy                ),
            .addr   ( addr                ),
            .data   ( wr_data             ),
            .we     ( step>=8 && step<=12 ),
            .q      ( history             )
        );
    end
endgenerate

endmodule
