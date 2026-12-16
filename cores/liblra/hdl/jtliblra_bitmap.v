/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_bitmap(
    input             rst, clk, pxl_cen, flip,
    input      [ 8:0] h, v,
    output reg [15:2] addr,
    output reg        cs,
    input             ok,
    input      [31:0] data,
    output     [ 3:0] pxl
);

reg [31:0] words[0:3];
reg [3:0] valid;
reg [6:0] fetch;
reg [13:0] base;
reg reverse, discard;
wire start = pxl_cen && h==336;
wire pop = pxl_cen && h<288 && &h[1:0];
wire [7:0] y = flip ? 8'd223-v[7:0] : v[7:0];
wire [13:0] row = 14'd128 + {y,6'd0} + {3'd0,y,3'd0};
wire [31:0] word = words[h[3:2]];
wire [1:0] byte_no = reverse ? h[1:0] : ~h[1:0];

assign pxl = valid[h[3:2]] ? word[{byte_no,3'b000}+:4] : 4'd0;

always @(posedge clk) begin
    if( rst ) begin
        cs      <= 0;
        valid   <= 0;
        fetch   <= 72;
        discard <= 0;
        addr    <= 0;
    end else begin
        if( pop ) valid[h[3:2]] <= 0;
        if( cs ) begin
            if( ok ) begin
                cs <= 0;
                discard <= 0;
                if( !discard ) begin
                    words[fetch[1:0]] <= {data[15:0],data[31:16]};
                    valid[fetch[1:0]] <= 1;
                    fetch <= fetch+1'd1;
                end
            end
        end else if( fetch<72 && !valid[fetch[1:0]] && !start ) begin
            addr <= reverse ? base-{7'd0,fetch} : base+{7'd0,fetch};
            cs <= 1;
        end
        if( start ) begin
            discard <= cs && !ok;
            fetch   <= v<224 ? 0 : 72;
            valid   <= 0;
            reverse <= flip;
            base    <= flip ? row+14'd71 : row;
        end
    end
end

endmodule
