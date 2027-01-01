/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-5-2021 */

module jtframe_volume(
    input            rst,
    input            clk,
    input            vs,
    input            peak,
    input            up,
    input            down,
    output     [7:0] vol
);

reg lock, vs_l, peaked;
reg [ 7:0] knob;

assign vol = knob;

always @(posedge clk) begin
    if( rst ) begin
        knob   <= 8'h80; // matching value in game_test.v
        vs_l   <= 0;
        lock   <= 0;
        peaked <= 0;
    end else begin      
        vs_l <= vs;  
        if(  peak ) peaked <= 1;
        if( !lock ) begin
            if( ~&knob && up && !peaked ) begin
                knob <= knob+8'd1;
            end
            if(  |knob && down ) begin
                knob <= knob-8'd1;
                peaked <= 0;
            end
            lock <= 1;
        end
        if( vs && !vs_l ) lock <= 0;
    end
end

endmodule