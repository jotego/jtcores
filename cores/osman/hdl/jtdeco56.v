/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jtdeco56 #(
    parameter WORDS=1,
    parameter ADDRESS_TABLE="deco56_address.hex",
    parameter XOR_TABLE="deco56_xor.hex",
    parameter SWAP_TABLE="deco56_swap.hex"
)(
    input                  clk,
    input           [10:0] logical1, logical2,
    input    [WORDS*16-1:0] din1, din2,
    output reg      [10:0] physical1, physical2,
    output   [WORDS*16-1:0] dout1, dout2
);

`include "deco_consts.vh"

reg [ 3:0] xor1, xor2;
reg [ 2:0] swap1, swap2;
reg [10:0] addr_tab [0:2047];
reg [ 3:0] xor_tab  [0:2047];
reg [ 2:0] swap_tab [0:2047];

initial begin
    $readmemh(ADDRESS_TABLE, addr_tab);
    $readmemh(XOR_TABLE,     xor_tab);
    $readmemh(SWAP_TABLE,    swap_tab);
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

function [15:0] xor_mask(input [3:0] index);
    case (index)
        4'd0:xor_mask=XORM0;   4'd1:xor_mask=XORM1;
        4'd2:xor_mask=XORM2;   4'd3:xor_mask=XORM3;
        4'd4:xor_mask=XORM4;   4'd5:xor_mask=XORM5;
        4'd6:xor_mask=XORM6;   4'd7:xor_mask=XORM7;
        4'd8:xor_mask=XORM8;   4'd9:xor_mask=XORM9;
        4'd10:xor_mask=XORM10; 4'd11:xor_mask=XORM11;
        4'd12:xor_mask=XORM12; 4'd13:xor_mask=XORM13;
        4'd14:xor_mask=XORM14; 4'd15:xor_mask=XORM15;
    endcase
endfunction

function [15:0] swap_bits(input [2:0] index, input [15:0] value);
    case (index)
        3'd0:swap_bits=`SWAP0(value); 3'd1:swap_bits=`SWAP1(value);
        3'd2:swap_bits=`SWAP2(value); 3'd3:swap_bits=`SWAP3(value);
        3'd4:swap_bits=`SWAP4(value); 3'd5:swap_bits=`SWAP5(value);
        3'd6:swap_bits=`SWAP6(value); 3'd7:swap_bits=`SWAP7(value);
    endcase
endfunction

function [15:0] decrypt_word(
    input [15:0] data,
    input [ 3:0] xor_key,
    input [ 2:0] swap_key
);
    reg [15:0] decoded;
    begin
        decoded = swap_bits(swap_key, {data[7:0], data[15:8]} ^ xor_mask(xor_key));
        decrypt_word = {decoded[7:0], decoded[15:8]};
    end
endfunction

genvar word_index;
generate
    for (word_index=0; word_index<WORDS; word_index=word_index+1) begin : gen_word
        assign dout1[word_index*16+:16] = decrypt_word(din1[word_index*16+:16], xor1, swap1);
        assign dout2[word_index*16+:16] = decrypt_word(din2[word_index*16+:16], xor2, swap2);
    end
endgenerate

endmodule
