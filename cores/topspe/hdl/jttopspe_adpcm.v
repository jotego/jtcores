/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_adpcm #(
    parameter LOOP = 0
)(
    input                 rst, clk, tick, wr,
    input      [ 2:0]     cmd,
    input      [ 7:0]     din,
    output reg [15:0]     rom_addr,
    output reg            rom_cs,
    input      [ 7:0]     rom_data,
    input                 rom_ok,
    output signed [11:0]  sound
);

reg [15:0] position;
reg [ 7:0] sample_byte;
reg        running, low_nibble, byte_ready, loop_reset;
wire       seek = wr && cmd == 3'd0;
wire       stop = wr && cmd == 3'd4;
wire       decoder_tick = tick && (!running || (byte_ready && !seek && !stop));
wire [3:0] nibble = low_nibble ? sample_byte[3:0] : sample_byte[7:4];

always @(posedge clk) begin
    loop_reset <= 0;
    if (rst) begin
        position    <= 0;
        running     <= 0;
        low_nibble  <= 0;
        byte_ready  <= 0;
        rom_addr    <= 0;
        rom_cs      <= 0;
        sample_byte <= 0;
    end else begin
        if (rom_cs) begin
            if (rom_ok) begin
                rom_cs <= 0;
                if (running && rom_addr == position) begin
                    sample_byte <= rom_data;
                    byte_ready  <= 1;
                end
            end
        end else if (running && !byte_ready) begin
            rom_addr <= position;
            rom_cs   <= 1;
        end

        if (running && decoder_tick) begin
            low_nibble <= !low_nibble;
            if (low_nibble) begin
                byte_ready <= 0;
                position   <= position + 16'd1;
                if (LOOP && position == 16'h0fff) begin
                    position   <= 0;
                    loop_reset <= 1;
                end
            end
        end

        if (seek) begin
            position   <= {din, 8'd0};
            byte_ready <= 0;
        end
        if (wr && cmd == 3'd2) running <= 1;
        if (stop) begin
            running    <= 0;
            low_nibble <= 0;
            byte_ready <= 0;
        end
    end
end

jt5205_adpcm u_decoder(
    .rst    ( rst || !running || loop_reset ),
    .clk    ( clk                           ),
    .cen_hf ( 1'b1                          ),
    .cen_lo ( decoder_tick                  ),
    .din    ( nibble                        ),
    .sound  ( sound                         )
);

endmodule
