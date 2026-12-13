/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

`timescale 1ns/1ps

module test;

reg clk = 0;
always #5 clk = ~clk;

reg        rst = 1, ctc_wr = 0, cmd0_wr = 0, cmd1_wr = 0;
reg  [2:0] cmd0 = 0, cmd1 = 0;
reg  [7:0] ctc_din = 0, cmd0_din = 0, cmd1_din = 0;
reg  [4:0] ready0 = 0, ready1 = 0;
wire       req0, req1, tick0, tick1;
wire [15:0] addr0, addr1;
wire signed [11:0] sound0, sound1;
integer cycles = 0, last_tick = 0, tick_count = 0;

always @(posedge clk) begin
    ready0 <= {ready0[3:0], req0};
    ready1 <= {ready1[3:0], req1};
    cycles <= cycles + 1;
    if (tick1) begin
        if (last_tick != 0 && cycles - last_tick != 64)
            $fatal(1, "CTC sample interval got %0d expected 64", cycles - last_tick);
        last_tick  <= cycles;
        tick_count <= tick_count + 1;
    end
end

jt5205_timing u_fixed(
    .clk     ( clk  ),
    .cen     ( 1'b1 ),
    .sel     ( 2'd2 ),
    .cen_lo  ( tick0 ),
    .cen_mid (       ),
    .cenb_lo (       ),
    .vclk_o  (       )
);

jttopspe_ctc u_ctc(
    .rst  ( rst     ),
    .clk  ( clk     ),
    .cen  ( 1'b1    ),
    .wr   ( ctc_wr  ),
    .din  ( ctc_din ),
    .dout (         ),
    .tick ( tick1   )
);

jttopspe_adpcm u_fixed_pcm(
    .rst      ( rst               ),
    .clk      ( clk               ),
    .tick     ( tick0             ),
    .wr       ( cmd0_wr           ),
    .cmd      ( cmd0              ),
    .din      ( cmd0_din          ),
    .rom_addr ( addr0             ),
    .rom_cs   ( req0              ),
    .rom_data ( 8'ha7 ^ addr0[7:0] ),
    .rom_ok   ( ready0[4]         ),
    .sound    ( sound0            )
);

jttopspe_adpcm #(
    .LOOP ( 1 )
) u_ctc_pcm(
    .rst      ( rst               ),
    .clk      ( clk               ),
    .tick     ( tick1             ),
    .wr       ( cmd1_wr           ),
    .cmd      ( cmd1              ),
    .din      ( cmd1_din          ),
    .rom_addr ( addr1             ),
    .rom_cs   ( req1              ),
    .rom_data ( 8'ha7 ^ addr1[7:0] ),
    .rom_ok   ( ready1[4]         ),
    .sound    ( sound1            )
);

task write0(input [2:0] cmd, input [7:0] data);
    @(negedge clk);
    cmd0 = cmd;
    cmd0_din = data;
    cmd0_wr = 1;
    @(negedge clk);
    cmd0_wr = 0;
endtask

task write1(input [2:0] cmd, input [7:0] data);
    @(negedge clk);
    cmd1 = cmd;
    cmd1_din = data;
    cmd1_wr = 1;
    @(negedge clk);
    cmd1_wr = 0;
endtask

task write_ctc(input [7:0] data);
    @(negedge clk);
    ctc_din = data;
    ctc_wr = 1;
    @(negedge clk);
    ctc_wr = 0;
endtask

initial begin
    repeat (4) @(negedge clk);
    rst = 0;
    write_ctc(8'h05);
    write_ctc(8'h02);
    fork
        begin
            write0(3'd0, 8'h23);
            write0(3'd2, 8'd0);
            wait (req0);
            if (addr0 != 16'h2300) $fatal(1, "Fixed channel started at %04x", addr0);
            wait (u_fixed_pcm.decoder_tick);
            @(posedge clk);
            if (u_fixed_pcm.nibble != 4'ha) $fatal(1, "Fixed channel did not play the high nibble first");
            @(negedge clk);
            wait (u_fixed_pcm.decoder_tick);
            @(posedge clk);
            if (u_fixed_pcm.nibble != 4'h7) $fatal(1, "Fixed channel did not play the low nibble second");
            wait (req0);
            if (addr0 != 16'h2301) $fatal(1, "Fixed channel next byte was %04x", addr0);
            repeat (200) @(negedge clk);
            if (sound0 == 0 || sound0 == -12'sd2) $fatal(1, "Fixed channel decoder remained idle");
            write0(3'd4, 8'd0);
            repeat (100) @(negedge clk);
            if (req0 || u_fixed_pcm.low_nibble) $fatal(1, "Fixed channel did not stop");
        end
        begin
            write1(3'd0, 8'h0f);
            write1(3'd2, 8'd0);
            wait (req1);
            if (addr1 != 16'h0f00) $fatal(1, "Variable channel started at %04x", addr1);
            repeat (200) @(negedge clk);
            if (sound1 == 0 || sound1 == -12'sd2) $fatal(1, "Variable channel decoder remained idle");
            wait (req1 && addr1 == 16'h0fff);
            wait (req1 && addr1 == 16'd0);
            if (tick_count < 512) $fatal(1, "Variable channel looped before playing the complete page");
        end
    join
    $display("PASS");
    $finish;
end

initial begin
    #1000000;
    $fatal(1, "Timed out waiting for ADPCM playback");
end

endmodule
