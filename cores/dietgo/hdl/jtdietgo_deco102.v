/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

// DECO102 permutation data from MAME, copyright Nicola Salmoria (BSD-3-Clause).
module jtdietgo_deco102(
    input      [18:1] cpu_addr,
    input             opcode,
    input      [15:0] encrypted,
    output     [18:1] rom_addr,
    output     [15:0] decrypted
);

wire [ 3:0] perm_sel = cpu_addr[8:5] ^ {1'b0, cpu_addr[18], 1'b0, opcode};
wire [ 3:0] xor_sel  = cpu_addr[4:1] ^ {opcode, 3'b001};
wire [15:0] rom_low;
reg  [15:0] scrambled, xor_mask;

assign rom_addr = {cpu_addr[18:17], rom_low};
assign rom_low  = 16'he9ba ^
    ({16{cpu_addr[ 1]}} & 16'hbe0b) ^
    ({16{cpu_addr[ 2]}} & 16'h5699) ^
    ({16{cpu_addr[ 3]}} & 16'h1322) ^
    ({16{cpu_addr[ 4]}} & 16'h0004) ^
    ({16{cpu_addr[ 5]}} & 16'h08a0) ^
    ({16{cpu_addr[ 6]}} & 16'h0089) ^
    ({16{cpu_addr[ 7]}} & 16'h0408) ^
    ({16{cpu_addr[ 8]}} & 16'h1212) ^
    ({16{cpu_addr[ 9]}} & 16'h08e0) ^
    ({16{cpu_addr[10]}} & 16'h5499) ^
    ({16{cpu_addr[11]}} & 16'h9a8b) ^
    ({16{cpu_addr[12]}} & 16'h1222) ^
    ({16{cpu_addr[13]}} & 16'h1200) ^
    ({16{cpu_addr[14]}} & 16'h0008) ^
    ({16{cpu_addr[15]}} & 16'h1210) ^
    ({16{cpu_addr[16]}} & 16'h00e0);

always @* begin
    case (perm_sel)
        4'h0   : scrambled = { encrypted[12], encrypted[ 8], encrypted[13], encrypted[11], encrypted[14], encrypted[10], encrypted[15], encrypted[ 9],
                               encrypted[ 3], encrypted[ 2], encrypted[ 1], encrypted[ 0], encrypted[ 4], encrypted[ 5], encrypted[ 6], encrypted[ 7] };
        4'h1   : scrambled = { encrypted[10], encrypted[11], encrypted[14], encrypted[12], encrypted[15], encrypted[13], encrypted[ 8], encrypted[ 9],
                               encrypted[ 6], encrypted[ 7], encrypted[ 5], encrypted[ 3], encrypted[ 0], encrypted[ 4], encrypted[ 2], encrypted[ 1] };
        4'h2   : scrambled = { encrypted[14], encrypted[13], encrypted[15], encrypted[ 9], encrypted[ 8], encrypted[12], encrypted[11], encrypted[10],
                               encrypted[ 7], encrypted[ 4], encrypted[ 1], encrypted[ 5], encrypted[ 6], encrypted[ 0], encrypted[ 3], encrypted[ 2] };
        4'h3   : scrambled = { encrypted[15], encrypted[14], encrypted[ 8], encrypted[ 9], encrypted[10], encrypted[11], encrypted[13], encrypted[12],
                               encrypted[ 1], encrypted[ 2], encrypted[ 7], encrypted[ 3], encrypted[ 4], encrypted[ 6], encrypted[ 0], encrypted[ 5] };
        4'h4   : scrambled = { encrypted[10], encrypted[ 9], encrypted[13], encrypted[14], encrypted[15], encrypted[ 8], encrypted[12], encrypted[11],
                               encrypted[ 5], encrypted[ 2], encrypted[ 1], encrypted[ 0], encrypted[ 3], encrypted[ 4], encrypted[ 7], encrypted[ 6] };
        4'h5   : scrambled = { encrypted[ 8], encrypted[ 9], encrypted[15], encrypted[14], encrypted[10], encrypted[11], encrypted[13], encrypted[12],
                               encrypted[ 0], encrypted[ 6], encrypted[ 5], encrypted[ 4], encrypted[ 1], encrypted[ 2], encrypted[ 3], encrypted[ 7] };
        4'h6   : scrambled = { encrypted[14], encrypted[ 8], encrypted[15], encrypted[ 9], encrypted[10], encrypted[11], encrypted[13], encrypted[12],
                               encrypted[ 4], encrypted[ 5], encrypted[ 3], encrypted[ 0], encrypted[ 2], encrypted[ 7], encrypted[ 6], encrypted[ 1] };
        4'h7   : scrambled = { encrypted[13], encrypted[11], encrypted[12], encrypted[10], encrypted[15], encrypted[ 9], encrypted[14], encrypted[ 8],
                               encrypted[ 6], encrypted[ 0], encrypted[ 7], encrypted[ 5], encrypted[ 1], encrypted[ 4], encrypted[ 3], encrypted[ 2] };
        4'h8   : scrambled = { encrypted[12], encrypted[11], encrypted[13], encrypted[10], encrypted[ 9], encrypted[ 8], encrypted[14], encrypted[15],
                               encrypted[ 0], encrypted[ 2], encrypted[ 4], encrypted[ 6], encrypted[ 7], encrypted[ 5], encrypted[ 3], encrypted[ 1] };
        4'h9   : scrambled = { encrypted[15], encrypted[13], encrypted[ 9], encrypted[ 8], encrypted[10], encrypted[11], encrypted[12], encrypted[14],
                               encrypted[ 2], encrypted[ 1], encrypted[ 0], encrypted[ 7], encrypted[ 6], encrypted[ 5], encrypted[ 4], encrypted[ 3] };
        4'ha   : scrambled = { encrypted[13], encrypted[ 8], encrypted[ 9], encrypted[10], encrypted[11], encrypted[12], encrypted[15], encrypted[14],
                               encrypted[ 6], encrypted[ 0], encrypted[ 1], encrypted[ 2], encrypted[ 3], encrypted[ 7], encrypted[ 4], encrypted[ 5] };
        4'hb   : scrambled = { encrypted[12], encrypted[11], encrypted[10], encrypted[ 8], encrypted[ 9], encrypted[13], encrypted[14], encrypted[15],
                               encrypted[ 6], encrypted[ 5], encrypted[ 4], encrypted[ 0], encrypted[ 7], encrypted[ 1], encrypted[ 2], encrypted[ 3] };
        4'hc   : scrambled = { encrypted[12], encrypted[15], encrypted[ 8], encrypted[13], encrypted[ 9], encrypted[11], encrypted[14], encrypted[10],
                               encrypted[ 6], encrypted[ 5], encrypted[ 4], encrypted[ 3], encrypted[ 2], encrypted[ 1], encrypted[ 0], encrypted[ 7] };
        4'hd   : scrambled = { encrypted[11], encrypted[12], encrypted[13], encrypted[14], encrypted[15], encrypted[ 8], encrypted[ 9], encrypted[10],
                               encrypted[ 4], encrypted[ 5], encrypted[ 7], encrypted[ 1], encrypted[ 6], encrypted[ 3], encrypted[ 2], encrypted[ 0] };
        4'he   : scrambled = { encrypted[13], encrypted[ 8], encrypted[12], encrypted[14], encrypted[11], encrypted[15], encrypted[10], encrypted[ 9],
                               encrypted[ 7], encrypted[ 6], encrypted[ 5], encrypted[ 4], encrypted[ 3], encrypted[ 2], encrypted[ 1], encrypted[ 0] };
        default: scrambled = { encrypted[15], encrypted[14], encrypted[13], encrypted[12], encrypted[11], encrypted[10], encrypted[ 9], encrypted[ 8],
                               encrypted[ 0], encrypted[ 6], encrypted[ 7], encrypted[ 4], encrypted[ 3], encrypted[ 2], encrypted[ 1], encrypted[ 5] };
    endcase
    case (xor_sel)
        4'h0   : xor_mask = 16'hb52c;
        4'h1   : xor_mask = 16'h2458;
        4'h2   : xor_mask = 16'h139a;
        4'h3   : xor_mask = 16'hc998;
        4'h4   : xor_mask = 16'hce8e;
        4'h5   : xor_mask = 16'h5144;
        4'h6   : xor_mask = 16'h0429;
        4'h7   : xor_mask = 16'haad4;
        4'h8   : xor_mask = 16'ha331;
        4'h9   : xor_mask = 16'h3645;
        4'ha   : xor_mask = 16'h69a3;
        4'hb   : xor_mask = 16'hac64;
        4'hc   : xor_mask = 16'h1a53;
        4'hd   : xor_mask = 16'h5083;
        4'he   : xor_mask = 16'h4dea;
        default: xor_mask = 16'hd237;
    endcase
end

assign decrypted = scrambled ^ xor_mask;

endmodule
