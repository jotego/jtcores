// SPDX-License-Identifier: GPL-3.0-or-later
// Two 512x256 pages in the 512 KiB Rev 4 SRAM. Render into one internal
// line while draining the other. The renderer can stall or finish early.
module jtframe_gamebub_lf (
    input wire clk, rst, pxl_cen, pxl2_cen, hs, vs, LHBL, LVBL,
    input wire [8:0] game_hdump, ln_addr,
    input wire [7:0] game_vrender,
    input wire [15:0] ln_data,
    input wire ln_we, ln_done, fb_keep,
    output wire ln_vs, ln_lvbl, ln_hs,
    output wire [7:0] ln_v,
    output wire [15:0] ln_pxl, ln_dout,
    output wire sram_ceN,
    output reg sram_weN, sram_oeN, sram_dataDir,
    output wire [1:0] sram_writeMaskN,
    output reg [17:0] sram_address,
    output reg [15:0] sram_dataOut,
    input wire [15:0] sram_dataIn
);
assign sram_ceN = rst;
assign sram_writeMaskN = 0;

// Match the MiSTer and NeptUNO line buffer phase. The game samples ln_pxl
// on pxl_cen, so the line RAM must already have delivered it by then.
reg pxl1_cen;
always @(posedge clk) pxl1_cen <= pxl2_cen & ~pxl_cen;

// Sample SRAM two clocks before pxl1_cen at the shortest pixel period.
// One clock for the synchronous line RAM read, one for the output register.
localparam FAST = `ifdef JTFRAME_SDRAM96 1 `else 0 `endif ;
localparam [15:0] LFBUF_CLR = `ifdef JTFRAME_LFBUF_CLR `JTFRAME_LFBUF_CLR `else 0 `endif ;
localparam [3:0] SAMPLE = FAST ? 4 : 2, SETUP = FAST ? 6 : 4,
                 WRITE = FAST ? 8 : 5, RELEASE_WE = FAST ? 11 : 7;

wire [15:0] fb_din;
wire [7:0] vread;
wire frame, fb_blank;
reg [8:0] last_x;
reg [7:0] read_y, write_y;
reg [3:0] phase;
reg copying, pending, line, done_l, fb_done, lhbl_l, page_l;
wire take_word = phase == SETUP && copying && page_l == frame;
wire last_word = game_hdump == last_x;
// Keep mode updates bank zero in place. Still clear the temporary line
// when a transparent pixel leaves the corresponding SRAM word untouched.
wire read_page = fb_keep ? 1'b0 : ~frame;
wire write_page = fb_keep ? 1'b0 : frame;

jtframe_lfbuf_line #(.OVERLAP(1)) u_line (
    .clk_ctrl(clk), .pxl_cen(pxl1_cen), .hdump(game_hdump), .vrender(game_vrender),
    .lhbl(LHBL), .lvbl(LVBL), .h_step(9'h100), .v_step(9'h100),
    .fb_clr(take_word), .fb_addr(game_hdump), .rd_addr(game_hdump),
    .fb_dout(sram_dataIn), .scr_we(phase == SAMPLE), .*
);

always @(posedge clk) begin
    if (rst) begin
        last_x <= 0;
        fb_done <= 0;
        phase <= 0;
        line <= 0;
        pending <= 0;
        copying <= 0;
        done_l <= 0;
        lhbl_l <= 0;
        page_l <= 0;
        read_y <= 0;
        write_y <= 0;
        sram_weN <= 1;
        sram_oeN <= 1;
        sram_dataDir <= 0;
        sram_address <= 0;
        sram_dataOut <= 0;
    end else begin
        phase <= pxl_cen ? 0 : phase + 1'd1;
        lhbl_l <= LHBL;
        if (lhbl_l && !LHBL) read_y <= vread;
        done_l <= ln_done;
        page_l <= frame;
        fb_done <= 0;

        // A renderer may finish before the previous row has drained.
        if (ln_done && !done_l) pending <= 1;

        case (phase)
            0: begin
                // The IS61WV25616 can drive DQ as soon as OE falls.
                // Release the FPGA pins one clock before enabling it.
                sram_dataDir <= 0;
                sram_address <= {read_page, read_y, game_hdump};
            end
            1: sram_oeN <= 0;
            SAMPLE: sram_oeN <= 1;
            SETUP: begin
                sram_dataDir <= take_word && !(fb_keep && fb_din == LFBUF_CLR);
                if (take_word) begin
                    sram_address <= {write_page, write_y, game_hdump};
                    sram_dataOut <= fb_din;
                    if (last_word) copying <= 0;
                end
                // Follow the raster for one complete pass, starting with
                // the next pixel. This includes wrapped prefetch addresses
                // and skips columns the core never reads. Hand the other
                // bank to the renderer on the very last transfer.
                if (pending && (!copying || last_word)) begin
                    pending <= 0;
                    fb_done <= 1;
                    if (!fb_blank) begin
                        last_x <= game_hdump;
                        write_y <= ln_v;
                        line <= ~line;
                        copying <= 1;
                    end
                end
            end
            WRITE: sram_weN <= ~sram_dataDir;
            RELEASE_WE: sram_weN <= 1;
            default: ;
        endcase
        // Never continue a late line into the next page.
        if (page_l != frame) begin
            pending <= 0;
            copying <= 0;
            fb_done <= 0;
        end
    end
end
endmodule
