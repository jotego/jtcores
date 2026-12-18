// SPDX-License-Identifier: GPL-3.0-or-later
// Two 512x256 pages in the 512 KiB Rev 4 SRAM. Render into one internal
// line while draining the other. The renderer can stall or finish early.
module jtframe_gamebub_lf (
    input wire clk, rst, pxl_cen, hs, vs, LHBL, LVBL,
    input wire [8:0] game_hdump, ln_addr,
    input wire [7:0] game_vrender,
    input wire [15:0] ln_data,
    input wire ln_we, ln_done,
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

// One read and one write per pixel. The short raster counts from 112
// to 511. Only those 400 columns are scanned out and need transferring.
localparam FAST = `ifdef JTFRAME_SDRAM96 1 `else 0 `endif ;
localparam [8:0] FIRST = FAST ? 9'd0 : 9'd112;
localparam [3:0] SAMPLE = FAST ? 5 : 3, SETUP = FAST ? 6 : 4,
                 WRITE = FAST ? 8 : 5, RELEASE_WE = FAST ? 11 : 7;

wire [15:0] fb_din;
wire [7:0] vread;
wire frame, fb_blank;
reg [8:0] fb_addr;
reg [7:0] read_y, write_y;
reg [3:0] phase;
reg copying, primed, pending, line, done_l, fb_done, lhbl_l, page_l;
wire take_word = phase == SETUP && copying && primed;

jtframe_lfbuf_line #(.OVERLAP(1)) u_line (
    .clk_ctrl(clk), .hdump(game_hdump), .vrender(game_vrender),
    .lhbl(LHBL), .lvbl(LVBL), .h_step(9'h100), .v_step(9'h100),
    .fb_clr(take_word), .rd_addr(game_hdump),
    .fb_dout(sram_dataIn), .scr_we(phase == SAMPLE), .*
);

always @(posedge clk) begin
    if (rst) begin
        fb_addr <= FIRST;
        fb_done <= 0;
        phase <= 0;
        line <= 0;
        pending <= 0;
        copying <= 0;
        primed <= 0;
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
        primed <= copying;

        // Acknowledge once the finished row owns the drain bank. Preserve
        // a one-cycle done pulse if the preceding row is still in flight.
        if (ln_done && !done_l) pending <= 1;
        if (pending && !copying) begin
            pending <= 0;
            fb_done <= 1;
            if (!fb_blank) begin
                write_y <= ln_v;
                line <= ~line;
                copying <= 1;
                fb_addr <= FIRST;
            end
        end

        case (phase)
            0: begin
                sram_dataDir <= 0;
                sram_oeN <= 0;
                sram_address <= {~frame, read_y, game_hdump};
            end
            SAMPLE: sram_oeN <= 1;
            SETUP: begin
                sram_dataDir <= take_word;
                if (take_word) begin
                    sram_address <= {page_l,write_y,fb_addr};
                    sram_dataOut <= fb_din;
                    fb_addr <= fb_addr + 1'd1;
                    if (&fb_addr) copying <= 0;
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
