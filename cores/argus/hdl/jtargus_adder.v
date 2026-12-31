/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_adder(
    input      [11:0] background, magnitude,
    input      [ 2:0] subtract,
    input             bg_en, obj_en,
    output     [11:0] px
);

generate
    genvar i;
    for (i=0; i<3; i=i+1) begin : lane
        wire [3:0] a = bg_en  ? background[4*i+:4] : 4'd0;
        wire [3:0] b = obj_en ? magnitude[4*i+:4]  : 4'd0;
        wire       s = subtract[i];
        wire [4:0] y = {1'b0,a} + {1'b0,b ^ {4{s}}} + {4'd0,s};

        assign px[4*i+:4] = s && !y[4] ? 4'd0 : y[3:0] ^ {4{!s && y[4]}};
    end
endgenerate

endmodule
