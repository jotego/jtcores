/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jthrdhd_main(
    input             rst, clk, cen, vblank, run, bootleg,
    input      [ 7:0] p1, p2,
    input      [15:0] dipsw,
    output reg        flip,
    output reg [ 7:0] sound_cmd,
    input      [ 7:0] sound_reply,
    output     [18:0] main_addr,
    output            main_cs,
    input             main_ok,
    input      [ 7:0] main_data,
    output     [15:0] cpu_addr,
    output     [ 7:0] cpu_dout,
    output            work_we, sprite_we, palette_we,
    input      [ 7:0] work_data, sprite_data, palette_data
);

wire m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, cpu_cen;
wire mem = !mreq_n && rfsh_n;
wire wr  = mem && !wr_n && cpu_cen;
wire [15:0] a = cpu_addr;
wire fixed_rom  = !a[15];
wire banked_rom = a[15:14] == 2'b10;
wire work_cs    = a[15:13] == 3'b110 && a[12:11] != 2'b11;
wire palette_cs = a[15:9]  == 7'h6c;
wire sprite_cs  = a[15:13] == 3'b111;
wire input_cs   = a == 16'hda00;
wire bank_cs    = a == 16'hda80;
wire sound_cs   = a == 16'hdb00;
wire flip_cs    = a == 16'hdb80;
wire prot_cs    = a[15:7] == 9'h1bb;

reg [3:0] bank;
reg [7:0] select_input, prot_latch;
reg [7:0] cpu_din;
reg last_vblank;

wire prot_check = a[0] ^ prot_latch[0];
wire [7:0] prot_data = {prot_latch[7] ? prot_latch[2] : prot_check,
                       1'b0, ~a[5], 2'b00,
                       prot_latch[7] ? prot_latch[0] : prot_check, 2'b00};
wire decrypt = fixed_rom && !bootleg && {a[14], a[11:10]} != 3'd2 &&
                            {a[14], a[11:10]} != 3'd7;
wire [7:0] rom_data = decrypt ? {main_data[7:5], main_data[3],
                                 main_data[4], main_data[2:0]} ^ 8'h58 : main_data;

assign main_addr  = fixed_rom ? {3'd0, bootleg && !m1_n, a[14:0]} :
                                {1'b0, bank, a[13:0]} + 19'h10000;
assign main_cs    = mem && !rd_n && (fixed_rom || banked_rom);
assign work_we    = wr && work_cs;
assign sprite_we  = wr && sprite_cs;
assign palette_we = wr && palette_cs;

always @* begin
    cpu_din = 8'hff;
    if (mem && !rd_n) begin
        case (1'b1)
            fixed_rom, banked_rom: cpu_din = rom_data;
            work_cs:               cpu_din = work_data;
            palette_cs:            cpu_din = palette_data;
            sprite_cs:             cpu_din = sprite_data;
            bank_cs:               cpu_din = sound_reply;
            prot_cs:               cpu_din = prot_data;
            input_cs: case (select_input)
                8'd0: cpu_din = p1;
                8'd1: cpu_din = p2;
                8'd2: cpu_din = dipsw[7:0];
                8'd3: cpu_din = dipsw[15:8];
                default: ;
            endcase
            default: ;
        endcase
    end
end

always @(posedge clk) begin
    last_vblank <= vblank;
    if (rst) begin
        bank         <= 0;
        select_input <= 0;
        sound_cmd    <= 0;
        prot_latch   <= 0;
        flip         <= 0;
    end else if (wr) begin
        if (bank_cs)  bank         <= cpu_dout[3:0];
        if (input_cs) select_input <= cpu_dout;
        if (sound_cs) sound_cmd    <= cpu_dout;
        if (prot_cs)  prot_latch   <= cpu_dout[7] ? cpu_dout : {7'd0, a[0]};
        if (flip_cs)  flip         <= cpu_dout[2];
    end
end

jtframe_z80_romwait #(
    .CLR_INT ( 1 )
) u_cpu(
    .rst_n   ( ~rst                     ),
    .clk     ( clk                      ),
    .cen     ( cen & run                ),
    .cpu_cen ( cpu_cen                  ),
    .int_n   ( ~(vblank & ~last_vblank) ),
    .nmi_n   ( 1'b1                     ),
    .busrq_n ( 1'b1                     ),
    .m1_n    ( m1_n                     ),
    .mreq_n  ( mreq_n                   ),
    .iorq_n  ( iorq_n                   ),
    .rd_n    ( rd_n                     ),
    .wr_n    ( wr_n                     ),
    .rfsh_n  ( rfsh_n                   ),
    .halt_n  (                          ),
    .busak_n (                          ),
    .A       ( cpu_addr                 ),
    .din     ( cpu_din                  ),
    .dout    ( cpu_dout                 ),
    .rom_cs  ( main_cs                  ),
    .rom_ok  ( main_ok                  )
);

endmodule
