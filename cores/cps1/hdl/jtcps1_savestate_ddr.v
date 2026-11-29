/* SPDX-License-Identifier: GPL-3.0-or-later */

// Four MiSTer slots at 0x3e000000, with 0x80000 bytes per slot. The
// controller expects the caller to park the game during state accesses.
// Requests are one-clock pulses. DDR transfers are single full-width words.
// Use cancel for a game reset and rst only when the DDR interface resets too.
module jtcps1_savestate_ddr #(
    parameter [15:0] PAYLOAD_QWORDS = 16'd32768, // 1 through 65533
    parameter [31:0] FORMAT_VERSION = 32'd2
)(
    input             clk,
    input             rst,
    input             cancel,

    input             save_req,
    input             load_req,
    input      [ 1:0] slot,
    input      [31:0] game_id,
    output            busy,
    output reg        done,
    output reg        rejected,

    output            state_req,
    output            state_wr,
    output reg [15:0] state_addr,
    output     [63:0] state_din,
    input      [63:0] state_dout,
    input             state_ack,

    output     [28:0] ddr_addr,
    output     [63:0] ddr_din,
    output            ddr_rd,
    output            ddr_we,
    input             ddr_busy,
    input      [63:0] ddr_dout,
    input             ddr_dout_ready
);

// DDR addresses count 64-bit words. The MiSTer header counts the words
// after it in units of 32 bits. The metadata and CRC each take one qword.
localparam [28:0] BASE = 29'h07c00000;
localparam [31:0] SIZE32 = ({16'd0, PAYLOAD_QWORDS} + 32'd2) << 1;
localparam [15:0] LAST_PAYLOAD = PAYLOAD_QWORDS - 16'd1;
localparam [15:0] CRC_OFFSET = PAYLOAD_QWORDS + 16'd2;

localparam [3:0] IDLE = 0, HEADER = 1, INVALIDATE = 2, METADATA = 3,
                 SNAPSHOT = 4, READ_WORD = 5, WRITE_WORD = 6, HASH_WORD = 7,
                 CHECKSUM = 8, PUBLISH = 9;

reg [ 3:0] phase;
reg [ 1:0] active_slot;
reg        loading, validating, read_pending, cancelling;
reg [31:0] active_game_id, change_count, crc;
reg [ 2:0] crc_byte;
reg [63:0] word_data;
reg [15:0] ddr_offset;

wire [63:0] metadata = {FORMAT_VERSION, active_game_id};
wire [63:0] checksum = {crc, ~crc};
wire read_phase = phase == HEADER || phase == READ_WORD ||
                  (loading && (phase == METADATA || phase == CHECKSUM));
wire write_phase = phase == INVALIDATE || phase == WRITE_WORD || phase == PUBLISH ||
                   (!loading && (phase == METADATA || phase == CHECKSUM));
wire read_accepted = ddr_rd && !ddr_busy;
wire read_done = ddr_dout_ready && (read_pending || read_accepted);
wire write_done = ddr_we && !ddr_busy;
wire ddr_in_flight = (read_phase && !read_done) || (write_phase && !write_done);

assign busy      = phase != IDLE;
assign state_req = phase == SNAPSHOT && !rst && !cancel && !cancelling;
assign state_wr  = state_req && loading;
assign state_din = word_data;
assign ddr_addr  = BASE + {11'd0, active_slot, ddr_offset};
assign ddr_rd    = read_phase && !read_pending && !rst;
assign ddr_we    = write_phase && !rst;

always @* begin
    case (phase)
        METADATA:   ddr_offset = 16'd1;
        READ_WORD,
        WRITE_WORD: ddr_offset = state_addr + 16'd2;
        CHECKSUM:   ddr_offset = CRC_OFFSET;
        default:    ddr_offset = 16'd0;
    endcase
end

assign ddr_din = phase == INVALIDATE ? {32'd0, change_count} :
                 phase == METADATA   ? metadata :
                 phase == CHECKSUM   ? checksum :
                 phase == PUBLISH    ? {SIZE32, change_count + 32'd1} : word_data;

// Reflected CRC-32 (IEEE), least significant byte of each qword first.
function [31:0] crc32_byte(input [31:0] previous, input [7:0] data);
    reg [31:0] next_crc;
    integer bit_index;
    begin
        next_crc = previous ^ {24'd0, data};
        for (bit_index=0; bit_index<8; bit_index=bit_index+1)
            next_crc = (next_crc >> 1) ^ (next_crc[0] ? 32'hedb88320 : 32'd0);
        crc32_byte = next_crc;
    end
endfunction

always @(posedge clk) begin
    done     <= 0;
    rejected <= 0;
    if (rst) begin
        phase        <= IDLE;
        read_pending <= 0;
        cancelling   <= 0;
        state_addr   <= 0;
    end else begin
        if (read_accepted) read_pending <= 1;
        if (read_done)     read_pending <= 0;

        if (cancel || cancelling) begin
            // Finish any bus command already presented to DDR, even if it
            // is stalled. A save only becomes visible after PUBLISH.
            cancelling <= ddr_in_flight;
            if (!ddr_in_flight) phase <= IDLE;
        end else case (phase)
            IDLE: if (save_req ^ load_req) begin
                active_slot    <= slot;
                active_game_id <= game_id;
                loading        <= load_req;
                validating     <= load_req;
                state_addr     <= 0;
                crc            <= 32'hffffffff;
                phase          <= HEADER;
            end
            HEADER: if (read_done) begin
                change_count <= ddr_dout[31:0];
                if (!loading) begin
                    phase <= INVALIDATE;
                end else if (ddr_dout[63:32] == SIZE32) begin
                    phase <= METADATA;
                end else begin
                    rejected <= 1;
                    phase    <= IDLE;
                end
            end
            // Clear only the size logically. Keeping the counter preserves
            // the previous file if the operation stops before publication.
            INVALIDATE: if (write_done) phase <= METADATA;
            METADATA: begin
                if (write_done) phase <= SNAPSHOT;
                if (read_done) begin
                    if (ddr_dout == metadata) begin
                        phase <= READ_WORD;
                    end else begin
                        rejected <= 1;
                        phase    <= IDLE;
                    end
                end
            end
            SNAPSHOT: if (state_ack) begin
                if (!loading) begin
                    word_data <= state_dout;
                    crc_byte  <= 0;
                    phase     <= HASH_WORD;
                end else if (state_addr == LAST_PAYLOAD) begin
                    done  <= 1;
                    phase <= IDLE;
                end else begin
                    state_addr <= state_addr + 1'b1;
                    phase      <= READ_WORD;
                end
            end
            READ_WORD: if (read_done) begin
                word_data <= ddr_dout;
                crc_byte  <= 0;
                phase     <= validating ? HASH_WORD : SNAPSHOT;
            end
            HASH_WORD: begin
                crc      <= crc32_byte(crc, word_data[{crc_byte, 3'b000} +: 8]);
                crc_byte <= crc_byte + 1'b1;
                if (&crc_byte) begin
                    if (!loading) begin
                        phase <= WRITE_WORD;
                    end else if (state_addr == LAST_PAYLOAD) begin
                        phase <= CHECKSUM;
                    end else begin
                        state_addr <= state_addr + 1'b1;
                        phase      <= READ_WORD;
                    end
                end
            end
            WRITE_WORD: if (write_done) begin
                if (state_addr == LAST_PAYLOAD) begin
                    phase <= CHECKSUM;
                end else begin
                    state_addr <= state_addr + 1'b1;
                    phase      <= SNAPSHOT;
                end
            end
            CHECKSUM: begin
                if (write_done) phase <= PUBLISH;
                if (read_done) begin
                    if (ddr_dout == checksum) begin
                        // Verify the entire slot before writing to live state.
                        validating <= 0;
                        state_addr <= 0;
                        phase      <= READ_WORD;
                    end else begin
                        rejected <= 1;
                        phase    <= IDLE;
                    end
                end
            end
            PUBLISH: if (write_done) begin
                done  <= 1;
                phase <= IDLE;
            end
            default: phase <= IDLE;
        endcase
    end
end

endmodule
