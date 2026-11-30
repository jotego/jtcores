/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_tile_rom(
    input             rst,
    input             clk,
    input             encrypted,
    input             cs,
    input      [16:0] addr,
    output reg [31:0] data,
    output reg        ok,
    output reg        sdr_cs,
    output     [17:0] sdr_addr,
    input      [15:0] sdr_data,
    input             sdr_ok
);

`include "deco_consts.vh"

reg [10:0] addr_tab [0:2047];
reg [ 3:0] xor_tab  [0:2047];
reg [ 2:0] swap_tab [0:2047];

initial begin
    $readmemh("deco56_address.hex", addr_tab);
    $readmemh("deco56_xor.hex",     xor_tab);
    $readmemh("deco56_swap.hex",    swap_tab);
end

localparam IDLE=3'd0, FIRST=3'd1, GAP=3'd2, SECOND=3'd3, HOLD=3'd4;
reg [ 2:0] state;
reg [16:0] word_addr;
reg [15:0] first_word;
wire [10:0] logical_addr = word_addr[10:0];
wire [10:0] physical_addr = addr_tab[logical_addr];

assign sdr_addr = {state == GAP || state == SECOND, word_addr[16:11],
                   encrypted ? physical_addr : logical_addr};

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

wire [15:0] decoded = swap_bits(swap_tab[logical_addr],
                               {sdr_data[7:0], sdr_data[15:8]} ^ xor_mask(xor_tab[physical_addr]));
wire [15:0] plane_word = encrypted ? {decoded[7:0], decoded[15:8]} : sdr_data;

always @(posedge clk) begin
    if (rst) begin
        state      <= IDLE;
        word_addr  <= 0;
        first_word <= 0;
        sdr_cs     <= 0;
        data       <= 0;
        ok         <= 0;
    end else case (state)
        IDLE: if (cs) begin
            word_addr <= addr;
            sdr_cs    <= 1;
            state     <= FIRST;
        end
        FIRST: if (sdr_ok) begin
            first_word <= plane_word;
            sdr_cs     <= 0;
            state      <= GAP;
        end
        GAP: begin
            sdr_cs <= 1;
            state  <= SECOND;
        end
        SECOND: if (sdr_ok) begin
            data   <= {plane_word, first_word};
            ok     <= 1;
            sdr_cs <= 0;
            state  <= HOLD;
        end
        HOLD: if (!cs) begin
            ok    <= 0;
            state <= IDLE;
        end
        default: state <= IDLE;
    endcase
end

endmodule
