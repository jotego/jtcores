// SPDX-License-Identifier: GPL-3.0-or-later
// Behavioral models for the primitives in the undocked Rev 4 video path.
// Round absolute edge times to picoseconds so the divided clocks stay in phase.
`timescale 1ps/1ps
module gamebub_clock #(parameter real PERIOD_PS=20000, PHASE=0)
    (input wire refclk, output bit clk);
    time origin;
    longint unsigned edge_count;
    initial begin
        @(posedge refclk);
        origin = $time;
        forever begin
            #(origin + time'((edge_count * 0.5 + PHASE / 360.0) * PERIOD_PS) - $time);
            clk = ~clk;
            edge_count++;
        end
    end
endmodule

module MMCME2_BASE #(
    parameter real CLKIN1_PERIOD=20, CLKFBOUT_MULT_F=1, CLKOUT0_DIVIDE_F=1, CLKOUT5_PHASE=0,
    parameter integer DIVCLK_DIVIDE=1, CLKOUT1_DIVIDE=1, CLKOUT2_DIVIDE=1,
                      CLKOUT3_DIVIDE=1, CLKOUT4_DIVIDE=1, CLKOUT5_DIVIDE=1
) (
    input wire CLKIN1, CLKFBIN, RST, PWRDWN,
    output wire CLKFBOUT, LOCKED, CLKOUT0, CLKOUT1, CLKOUT2, CLKOUT3, CLKOUT4, CLKOUT5
);
    localparam real VCO_PS = 1000.0 * CLKIN1_PERIOD * DIVCLK_DIVIDE / CLKFBOUT_MULT_F;
    gamebub_clock #(VCO_PS * CLKOUT0_DIVIDE_F) aux  (CLKIN1, CLKOUT0);
    gamebub_clock #(VCO_PS * CLKOUT1_DIVIDE) sys    (CLKIN1, CLKOUT1);
    gamebub_clock #(VCO_PS * CLKOUT2_DIVIDE) lcd    (CLKIN1, CLKOUT2);
    gamebub_clock #(VCO_PS * CLKOUT3_DIVIDE) spi    (CLKIN1, CLKOUT3);
    gamebub_clock #(VCO_PS * CLKOUT4_DIVIDE) half   (CLKIN1, CLKOUT4);
    gamebub_clock #(VCO_PS * CLKOUT5_DIVIDE, CLKOUT5_PHASE) ram (CLKIN1, CLKOUT5);
    bit [7:0] lock_delay;
    always @(posedge CLKIN1) lock_delay <= RST || PWRDWN ? 0 : {lock_delay[6:0],1'b1};
    assign LOCKED = lock_delay[7];
    assign CLKFBOUT = CLKIN1;
endmodule

module BUFG(input wire I, output wire O);
    assign O = I;
endmodule

module xpm_cdc_single #(
    parameter DEST_SYNC_FF=4, INIT_SYNC_FF=0, SIM_ASSERT_CHK=0, SRC_INPUT_REG=1
) (input wire dest_clk, src_clk, src_in, output wire dest_out);
    bit src;
    bit [DEST_SYNC_FF-1:0] sync;
    always @(posedge src_clk) src <= src_in;
    always @(posedge dest_clk) sync <= {sync[DEST_SYNC_FF-2:0], SRC_INPUT_REG ? src : src_in};
    assign dest_out = sync[DEST_SYNC_FF-1];
endmodule

module xpm_cdc_sync_rst #(
    parameter DEST_SYNC_FF=4, INIT=1, INIT_SYNC_FF=0, SIM_ASSERT_CHK=0
) (input wire dest_clk, src_rst, output wire dest_rst);
    bit [DEST_SYNC_FF-1:0] sync = {DEST_SYNC_FF{INIT[0]}};
    always @(posedge dest_clk) sync <= {sync[DEST_SYNC_FF-2:0],src_rst};
    assign dest_rst = sync[DEST_SYNC_FF-1];
endmodule

module xpm_cdc_handshake #(
    parameter DEST_EXT_HSK=0, DEST_SYNC_FF=2, INIT_SYNC_FF=1, SIM_ASSERT_CHK=1,
              SRC_SYNC_FF=2, WIDTH=32
) (
    input wire src_clk, src_send, dest_clk, dest_ack,
    input wire [WIDTH-1:0] src_in,
    output wire src_rcv, output reg dest_req, output reg [WIDTH-1:0] dest_out
);
    wire sent;
    xpm_cdc_single #(DEST_SYNC_FF) req(dest_clk, src_clk, src_send, sent);
    xpm_cdc_single #(SRC_SYNC_FF) ack(src_clk, dest_clk, sent, src_rcv);
    bit prev;
    always @(posedge dest_clk) begin
        prev <= sent;
        dest_req <= sent && !prev;
        if (sent && !prev) dest_out <= src_in;
    end
endmodule

// Equal-width, first-word-fall-through configuration used by Framebuffer.
// Cross the pointers after two destination edges. Only the flags and data
// consumed by the framework are modeled.
module xpm_fifo_async #(
    parameter FIFO_WRITE_DEPTH=1024, WRITE_DATA_WIDTH=32, READ_DATA_WIDTH=32,
              CDC_SYNC_STAGES=2, READ_MODE="fwft", FIFO_READ_LATENCY=1,
              CASCADE_HEIGHT=0, DOUT_RESET_VALUE="0", ECC_MODE="no_ecc",
              FIFO_MEMORY_TYPE="auto", FULL_RESET_VALUE=0, PROG_EMPTY_THRESH=10,
              PROG_FULL_THRESH=10, RD_DATA_COUNT_WIDTH=11, WR_DATA_COUNT_WIDTH=11,
              RELATED_CLOCKS=0, SIM_ASSERT_CHK=0, USE_ADV_FEATURES="0707", WAKEUP_TIME=0
) (
    input wire rst, rd_clk, rd_en, wr_clk, wr_en, sleep, injectdbiterr, injectsbiterr,
    input wire [WRITE_DATA_WIDTH-1:0] din,
    output wire [READ_DATA_WIDTH-1:0] dout,
    output wire empty, full, rd_rst_busy, wr_rst_busy,
    output wire almost_empty, almost_full, data_valid, dbiterr, overflow, prog_empty,
                prog_full, sbiterr, underflow, wr_ack,
    output wire [RD_DATA_COUNT_WIDTH-1:0] rd_data_count,
    output wire [WR_DATA_COUNT_WIDTH-1:0] wr_data_count
);
    localparam AW = $clog2(FIFO_WRITE_DEPTH);
    bit [WRITE_DATA_WIDTH-1:0] mem [0:FIFO_WRITE_DEPTH-1];
    bit [AW:0] wr, rd, rd1, rd2, wr1, wr2;
    initial if (WRITE_DATA_WIDTH != READ_DATA_WIDTH || READ_MODE != "fwft" ||
                CDC_SYNC_STAGES != 2 || (1 << AW) != FIFO_WRITE_DEPTH)
        $fatal(1, "Unsupported framebuffer FIFO configuration");
    always @(posedge wr_clk) begin
        rd1 <= rd;
        rd2 <= rd1;
        if (rst) wr <= 0;
        else if (wr_en && !full) begin
            mem[wr[AW-1:0]] <= din;
            wr <= wr + 1'b1;
        end
    end
    always @(posedge rd_clk) begin
        wr1 <= wr;
        wr2 <= wr1;
        if (rst) rd <= 0;
        else if (rd_en && !empty) rd <= rd + 1'b1;
    end
    assign wr_rst_busy = rst;
    assign rd_rst_busy = rst;
    assign dout = mem[rd[AW-1:0]];
    assign full = wr == {~rd2[AW],rd2[AW-1:0]};
    assign empty = rd == wr2;
endmodule
