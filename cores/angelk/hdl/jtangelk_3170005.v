/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtangelk_3170005(
    input  [14:0] addr,
    input         opcode,
    input  [ 7:0] encrypted,
    output [ 7:0] decrypted
);

wire [ 5:0] row = {addr[14], addr[12], addr[9], addr[6], addr[3], addr[0]};
wire [ 3:0] in_even = {encrypted[6], encrypted[4], encrypted[2], encrypted[0]};
wire [11:0] mode_key;
wire [ 7:0] permutation;
wire [ 3:0] xor_mask, out_even;
reg  [23:0] key;

always @* begin
    case (row)
        6'h00: key = 24'h78e_8da;
        6'h01: key = 24'hb46_1e7;
        6'h02: key = 24'h397_9cd;
        6'h03: key = 24'h1b9_879;
        6'h04: key = 24'h4e6_e44;
        6'h05: key = 24'h1bc_4b7;
        6'h06: key = 24'he4f_87e;
        6'h07: key = 24'h723_2d2;
        6'h08: key = 24'h939_87d;
        6'h09: key = 24'h631_633;
        6'h0a: key = 24'h8d4_2df;
        6'h0b: key = 24'hc9d_633;
        6'h0c: key = 24'he43_d2e;
        6'h0d: key = 24'h1e5_e1b;
        6'h0e: key = 24'h1e3_272;
        6'h0f: key = 24'hc66_c64;
        6'h10: key = 24'h63f_631;
        6'h11: key = 24'h2d9_9cd;
        6'h12: key = 24'he43_63f;
        6'h13: key = 24'h1e2_d8b;
        6'h14: key = 24'hd29_9cf;
        6'h15: key = 24'hc66_4eb;
        6'h16: key = 24'he14_4b2;
        6'h17: key = 24'hc9b_e4f;
        6'h18: key = 24'h87c_e48;
        6'h19: key = 24'hb40_e15;
        6'h1a: key = 24'h39b_4e7;
        6'h1b: key = 24'hb10_4e1;
        6'h1c: key = 24'h270_b18;
        6'h1d: key = 24'h870_e41;
        6'h1e: key = 24'hd8b_365;
        6'h1f: key = 24'hb40_2db;
        6'h20: key = 24'h4e0_87a;
        6'h21: key = 24'hc6e_278;
        6'h22: key = 24'h782_6c3;
        6'h23: key = 24'h367_1e7;
        6'h24: key = 24'h2d4_e17;
        6'h25: key = 24'h932_391;
        6'h26: key = 24'h1b3_27c;
        6'h27: key = 24'h635_270;
        6'h28: key = 24'h6ca_1ea;
        6'h29: key = 24'hc92_1e2;
        6'h2a: key = 24'h1b1_93c;
        6'h2b: key = 24'h1b3_27d;
        6'h2c: key = 24'h720_e4b;
        6'h2d: key = 24'hc9a_c6c;
        6'h2e: key = 24'h8d7_e4e;
        6'h2f: key = 24'he48_399;
        6'h30: key = 24'h4bb_9c8;
        6'h31: key = 24'hd24_9c6;
        6'h32: key = 24'he17_b48;
        6'h33: key = 24'h72d_78c;
        6'h34: key = 24'h39c_6cb;
        6'h35: key = 24'h4e0_c94;
        6'h36: key = 24'h727_9c3;
        6'h37: key = 24'h87d_c9c;
        6'h38: key = 24'he4a_6c1;
        6'h39: key = 24'he17_b48;
        6'h3a: key = 24'hb42_271;
        6'h3b: key = 24'hb4a_8dc;
        6'h3c: key = 24'h1ea_36c;
        6'h3d: key = 24'hc6c_e4c;
        6'h3e: key = 24'h724_4ea;
        6'h3f: key = 24'h722_c98;
        default: key = 24'h0;
    endcase
end

assign mode_key = opcode ? key[23:12] : key[11:0];
assign {permutation, xor_mask} = mode_key;
assign out_even = {in_even[permutation[7:6]], in_even[permutation[5:4]],
                   in_even[permutation[3:2]], in_even[permutation[1:0]]} ^ xor_mask;
assign decrypted = {encrypted[7], out_even[3], encrypted[5], out_even[2],
                    encrypted[3], out_even[1], encrypted[1], out_even[0]};

endmodule
