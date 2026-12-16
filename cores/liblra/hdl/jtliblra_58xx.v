/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_58xx(
    input             rst, clk, run, we,
    input      [ 3:0] addr, din,
    input      [15:0] pins,
    output     [ 3:0] dout
);

reg [3:0] ram[0:15];
reg [3:0] prev_coins, prev_btn;
reg [3:0] price[0:1], award[0:1];
reg [2:0] count[0:1];
reg [7:0] credits;
wire [3:0] coins = ~pins[3:0];
wire [3:0] btn = ~pins[15:12];
wire [3:0] inserted = coins & ~prev_coins;
wire [3:0] pressed = btn & ~prev_btn;
wire [1:0] spend = ram[9]!=0 ? 2'd0 :
                   pressed[2] ? {1'b0,credits>=1} :
                   pressed[3] && credits>=2 ? 2'd2 : 2'd0;
reg [3:0] add;
reg [2:0] next_count[0:1];
wire [7:0] balance = credits + {4'd0,add} - {6'd0,spend};
wire [7:0] tens = balance / 8'd10;
wire [7:0] units = balance % 8'd10;
assign dout = ram[addr];

integer slot;
always @* begin
    add = 0;
    for( slot=0; slot<2; slot=slot+1 ) begin
        next_count[slot] = count[slot];
        if( inserted[slot] ) begin
            next_count[slot] = count[slot]+3'd1;
            if( next_count[slot]>=price[slot][2:0] ) begin
                add = award[slot]-{3'b0,price[slot][3]};
                next_count[slot] = next_count[slot]-price[slot][2:0];
            end else if( price[slot][3] ) add = 1;
        end
    end
    if( inserted[3] ) add = 1;
end

function [6:0] advance(input [6:0] state);
    advance = (state>>1) ^ (state[0] ? 7'h48 : 7'h00);
endfunction

function [3:0] response(input [6:0] state);
    integer n;
    reg [6:0] s;
    begin
        s = state;
        response = 4'hf;
        for( n=0; n<7; n=n+1 ) begin
            if( s[0] ) response = response ^ ~ram[n<3 ? 11-n : 18-n];
            s = advance(s);
        end
    end
endfunction

reg [6:0] seed, steps;
reg [2:0] result;
integer i;
always @(posedge clk) begin
    if( rst ) begin
        for( i=0; i<16; i=i+1 ) ram[i] <= 0;
        for( i=0; i<2; i=i+1 ) begin
            price[i] <= 1;
            award[i] <= 1;
            count[i] <= 0;
        end
        credits    <= 0;
        prev_coins <= 0;
        prev_btn   <= 0;
        steps      <= 0;
        result     <= 0;
        seed       <= 0;
    end else begin
        if( steps!=0 ) begin
            seed  <= advance(seed);
            steps <= steps-1'd1;
        end else if( result!=0 ) begin
            ram[{1'b0,result}] <= response(seed);
            result <= result+1'd1;
            seed   <= advance(seed);
        end
        if( run ) case( ram[8] )
            1: {ram[7],ram[6],ram[5],ram[4]} <= ~pins;
            2: begin
                {price[0],award[0]} <= {ram[9],ram[10]};
                {price[1],award[1]} <= {ram[11],ram[12]};
            end
            3: begin
                prev_coins <= coins;
                prev_btn   <= btn;
                count[0]   <= next_count[0];
                count[1]   <= next_count[1];
                credits    <= balance;
                if( add!=0 ) ram[0] <= add;
                if( spend!=0 ) ram[1] <= {2'd0,spend};
                ram[2] <= tens[3:0];
                ram[3] <= units[3:0];
                ram[4] <= ~pins[7:4];
                ram[5] <= {btn[2],pressed[2],btn[0],pressed[0]};
                ram[6] <= ~pins[11:8];
                ram[7] <= {btn[3],pressed[3],btn[1],pressed[1]};
            end
            4: for( i=0; i<4; i=i+1 )
                {ram[2*i+1],ram[2*i]} <= {2{~pins[i*4+:4]}};
            5: begin
                seed   <= 7'h22;
                steps  <= {ram[9][2:0],ram[10]};
                result <= 1;
                ram[0] <= 0;
            end
            default:;
        endcase
        if( we ) ram[addr] <= din;
    end
end

endmodule
