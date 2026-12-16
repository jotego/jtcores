/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_snd(
    input                   rst, clk, cen,
    input                   main_we, snd_we,
    input            [ 9:0] main_addr, snd_addr,
    input            [ 7:0] main_data, snd_data,
    output           [ 7:0] wave_addr,
    input            [ 7:0] wave_data,
    output reg signed[10:0] mix
);

reg [22:0] phase[0:7];
reg [19:0] freq[0:7];
reg [ 2:0] wave[0:7];
reg [ 3:0] volume[0:7];
reg [ 7:0] position[0:7];
reg [ 2:0] voice;
reg [ 3:0] level;
reg active, valid, last;
reg signed [10:0] accum;

wire [22:0] advanced = phase[voice]+{3'd0,freq[voice]};
wire signed [3:0] sample = {~wave_data[3],wave_data[2:0]};
wire signed [4:0] gain = {1'b0,level};
wire signed [8:0] product = sample*gain;
wire signed [10:0] sum = accum+{{2{product[8]}},product};

assign wave_addr = {wave[voice],phase[voice][22:18]};

genvar k;
generate for(k=0;k<8;k=k+1) begin : channels
    wire from_snd = snd_we && snd_addr[9:3]==k;
    wire write = from_snd || (main_we && main_addr[9:3]==k);
    wire [2:0] offset = from_snd ? snd_addr[2:0] : main_addr[2:0];
    wire [7:0] data = from_snd ? snd_data : main_data;
    always @(posedge clk) begin
        if( rst ) begin
            phase[k]    <= 0;
            position[k] <= 0;
            wave[k]     <= 0;
            freq[k]     <= 0;
            volume[k]   <= 0;
        end else begin
            if( active && voice==k && volume[k]!=0 ) phase[k] <= advanced;
            if( write ) case( offset )
                2: if( position[k]!=data ) begin
                    position[k] <= data;
                    phase[k][22:18] <= data[4:0];
                end
                3: volume[k] <= data[3:0];
                4: freq[k][7:0] <= data;
                5: freq[k][15:8] <= data;
                6: {wave[k],freq[k][19:16]} <= data[6:0];
                default:;
            endcase
        end
    end
end endgenerate

always @(posedge clk) begin
    if( rst ) begin
        active <= 0;
        valid  <= 0;
        voice  <= 0;
        mix    <= 0;
        accum  <= 0;
    end else begin
        valid <= active;
        if( cen ) begin
            voice  <= 0;
            active <= 1;
            accum  <= 0;
        end else if( active ) begin
            level  <= volume[voice];
            voice  <= voice+1'd1;
            last   <= &voice;
            active <= !(&voice);
        end
        if( valid ) begin
            accum <= sum;
            if( last ) mix <= sum;
        end
    end
end

endmodule
