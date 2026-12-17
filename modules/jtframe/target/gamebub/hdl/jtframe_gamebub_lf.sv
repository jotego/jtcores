// SPDX-License-Identifier: GPL-3.0-or-later
// Two 512x256 pages in the 512 KiB Rev 4 SRAM. One 12-clock pixel has
// a four-cycle display read followed by two four-cycle write slots.
// The JTFRAME line controller provides virtual blanking to the renderer.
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
wire [15:0] fb_din;
wire [7:0] vread;
wire frame, fb_blank;
reg [8:0] fb_addr;
reg [7:0] read_y;
reg [3:0] phase;
reg copying, done_l, fb_done, lhbl_l;

jtframe_lfbuf_line u_line (
    .clk_ctrl(clk), .hdump(game_hdump), .vrender(game_vrender),
    .lhbl(LHBL), .lvbl(LVBL), .h_step(9'h100), .v_step(9'h100),
    .line(1'b0), .fb_clr(1'b0), .rd_addr(game_hdump),
    .fb_dout(sram_dataIn), .scr_we(phase == 3), .*
);

always @(posedge clk) begin
    if (rst) begin
        fb_addr <= 0;
        fb_done <= 0;
        phase <= 0;
        copying <= 0;
        done_l <= 0;
        lhbl_l <= 0;
        read_y <= 0;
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
        fb_done <= 0;
        if (ln_done && !done_l) begin
            copying <= !fb_blank;
            fb_done <= fb_blank;
        end
        case (phase)
            0: begin
                sram_dataDir <= 0;
                sram_oeN <= 0;
                sram_address <= {~frame, read_y, game_hdump};
            end
            3: sram_oeN <= 1;
            4,8: begin
                sram_dataDir <= copying;
                if (copying) begin
                    sram_address <= {frame,ln_v,fb_addr};
                    sram_dataOut <= fb_din;
                    fb_addr <= fb_addr + 1'd1;
                    if (&fb_addr) begin
                        copying <= 0;
                        fb_done <= 1;
                    end
                end
            end
            5,9: sram_weN <= ~sram_dataDir;
            7,11: sram_weN <= 1;
            default: ;
        endcase
    end
end
endmodule
