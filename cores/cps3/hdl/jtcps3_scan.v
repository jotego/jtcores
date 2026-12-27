/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 29-3-2026 */

module jtcps3_scan #(
    parameter CMDW=96
)(
    input               rst,
    input               clk,
    input               ln_hs,
    input               ln_vs,
    input               ln_lvbl,
    input       [ 8:0]  ln_v,
    input               xfer_busy,
    input               obj_busy,
    input               scr_busy,
    input       [ 9:0]  objlim,
    input       [ 9:0]  vb_end, vcnt_end,
    input       [ 8:0]  v_step,

    output reg  [ 8:0]  scan_v,
    output reg  [12:2]  scn_vaddr,
    input       [31:0]  scn_vdata,

    output reg          obj_draw,
    output reg          scr_draw,
    output reg  [CMDW-1:0] cmd,
    output reg          line_done,
    output reg          busy,
    input       [ 3:0]  gfx_en
);

localparam ST_IDLE      = 3'd0,
           ST_SCAN      = 3'd1,
           ST_W0_REQ    = 3'd2,
           ST_W0_WAIT   = 3'd3,
           ST_W0        = 3'd4,
           ST_WAIT_DRAW = 3'd5,
           ST_LINE_DONE = 3'd6;

localparam INVALID_Y  = 2'd0,
           IS_TILEMAP = 2'd0;

reg        ln_vs_l;
reg [ 2:0] st;
reg [ 8:0] last_line_l;
reg [31:0] cmd_w0;
reg [ 9:0] entry;
reg        word1;
reg        tag0_ok, tag1_ok, tag2_ok,
           tag0_w1, tag1_w1, tag2_w1;
reg [ 8:0] tag0_entry, tag1_entry, tag2_entry;
reg        chk_ok, chk_visible, chk_tilemap;
reg [ 8:0] chk_entry;
reg [31:0] data_w2, chk_w1, chk_w2;
reg        data_tilemap;
reg [ 7:0] data_height;

wire       chk_hit, rd_ok, pipe_busy;
wire       draw_busy;
wire       scr_en, obj_en;
wire [8:0] visible_lines, zoom_lines, last_line;
wire [17:0] zoom_line_prod, zoom_line_ceil;

assign draw_busy    = obj_busy | scr_busy | obj_draw | scr_draw;
assign rd_ok        = word1 || entry < objlim;
assign pipe_busy    = tag0_ok | tag1_ok | tag2_ok | chk_ok;
assign chk_hit      = chk_ok && chk_visible && chk_w2[3:2] != INVALID_Y &&
                      (chk_tilemap ? scr_en : obj_en);
assign scr_en       = gfx_en[1];
assign obj_en       = gfx_en[3];
assign visible_lines= vcnt_end[8:0] - vb_end[8:0];
assign zoom_line_prod = { 9'd0, visible_lines } * v_step;
assign zoom_line_ceil = zoom_line_prod + 18'h0ff;
assign zoom_lines   = zoom_line_ceil[16:8];
assign last_line    = v_step > 9'h100 ? zoom_lines - 9'd1 : visible_lines - 9'd1;

function visible_line;
    input [8:0] line;
    input [9:0] base_raw;
    input [7:0] height;
    reg signed [11:0] line_i, base_i, end_i;
begin
    line_i = { 3'd0, line };
    base_i = base_raw[9] ? { 2'b11, base_raw } : { 2'b00, base_raw };
    end_i  = base_i + { 4'd0, height } - 12'd1;
    visible_line = height != 0 && line_i >= base_i && line_i <= end_i;
end
endfunction

function check_sprite_visible;
    input [8:0] line;
    input [9:0] ypos;
    input [7:0] height;
    reg   [10:0] ypos_sum;
    reg   [ 9:0] base_raw;
begin
    ypos_sum       = { 1'b0, ypos } + { 3'd0, height[7:1] };
    base_raw       = ~ypos_sum[9:0] - 10'd17;
    check_sprite_visible = visible_line(line, base_raw, height);
end
endfunction

function check_tilemap_visible;
    input [8:0] line;
    input [9:0] ypos;
    input [7:0] height;
    reg   [9:0] base_raw;
begin
    base_raw        = ~ypos - 10'd18;
    check_tilemap_visible = visible_line(line, base_raw, height);
end
endfunction

task restart_scan(input [9:0] first);
begin
    entry   <= first;
    word1   <= 1'b0;
    tag0_ok <= 1'b0;
    tag1_ok <= 1'b0;
    tag2_ok <= 1'b0;
    chk_ok  <= 1'b0;
end
endtask

`ifdef SIMULATION
`ifdef CPS3_STATS
integer sim_frame_num;
integer sim_line_cycles, sim_line_scr_cycles, sim_line_obj_cycles,
        sim_line_draw_cycles, sim_line_overlap_cycles;
integer sim_frame_lines, sim_frame_cycles, sim_frame_scr_cycles,
        sim_frame_obj_cycles, sim_frame_draw_cycles, sim_frame_overlap_cycles;
real    sim_avg_line_cycles, sim_avg_scr_cycles, sim_avg_obj_cycles,
        sim_avg_draw_cycles, sim_avg_nondraw_cycles, sim_avg_overlap_cycles;
real    sim_draw_pct, sim_idle_pct, sim_scr_draw_pct, sim_obj_draw_pct;
reg     sim_busy_l;
reg [8:0] sim_scan_v_l;

task sim_reset_line;
begin
    sim_line_cycles        = 0;
    sim_line_scr_cycles    = 0;
    sim_line_obj_cycles    = 0;
    sim_line_draw_cycles   = 0;
    sim_line_overlap_cycles= 0;
end
endtask

task sim_reset_frame;
begin
    sim_frame_lines         = 0;
    sim_frame_cycles        = 0;
    sim_frame_scr_cycles    = 0;
    sim_frame_obj_cycles    = 0;
    sim_frame_draw_cycles   = 0;
    sim_frame_overlap_cycles= 0;
end
endtask

task sim_commit_line;
begin
    if( sim_line_cycles != 0 ) begin
        sim_frame_lines          = sim_frame_lines + 1;
        sim_frame_cycles         = sim_frame_cycles + sim_line_cycles;
        sim_frame_scr_cycles     = sim_frame_scr_cycles + sim_line_scr_cycles;
        sim_frame_obj_cycles     = sim_frame_obj_cycles + sim_line_obj_cycles;
        sim_frame_draw_cycles    = sim_frame_draw_cycles + sim_line_draw_cycles;
        sim_frame_overlap_cycles = sim_frame_overlap_cycles + sim_line_overlap_cycles;
    end
end
endtask

task sim_report_frame;
begin
    if( sim_frame_lines != 0 && sim_frame_cycles != 0 ) begin
        sim_avg_line_cycles    = sim_frame_cycles;
        sim_avg_scr_cycles     = sim_frame_scr_cycles;
        sim_avg_obj_cycles     = sim_frame_obj_cycles;
        sim_avg_draw_cycles    = sim_frame_draw_cycles;
        sim_avg_overlap_cycles = sim_frame_overlap_cycles;

        sim_avg_line_cycles    = sim_avg_line_cycles    / sim_frame_lines;
        sim_avg_scr_cycles     = sim_avg_scr_cycles     / sim_frame_lines;
        sim_avg_obj_cycles     = sim_avg_obj_cycles     / sim_frame_lines;
        sim_avg_draw_cycles    = sim_avg_draw_cycles    / sim_frame_lines;
        sim_avg_overlap_cycles = sim_avg_overlap_cycles / sim_frame_lines;
        sim_avg_nondraw_cycles = sim_avg_line_cycles - sim_avg_draw_cycles;
        sim_draw_pct           = (sim_frame_draw_cycles * 100.0) / sim_frame_cycles;
        sim_idle_pct           = 100.0 - sim_draw_pct;

        if( sim_frame_draw_cycles != 0 ) begin
            sim_scr_draw_pct = (sim_frame_scr_cycles * 100.0) / sim_frame_draw_cycles;
            sim_obj_draw_pct = (sim_frame_obj_cycles * 100.0) / sim_frame_draw_cycles;
        end else begin
            sim_scr_draw_pct = 0.0;
            sim_obj_draw_pct = 0.0;
        end

        $display(
            "jtcps3_scan frame %0d stats: lines=%0d avg_line=%0.2f avg_draw=%0.2f avg_wait=%0.2f avg_scr=%0.2f avg_obj=%0.2f draw=%0.2f%% idle=%0.2f%% scr/draw=%0.2f%% obj/draw=%0.2f%% overlap=%0.2f",
            sim_frame_num, sim_frame_lines,
            sim_avg_line_cycles, sim_avg_draw_cycles, sim_avg_nondraw_cycles,
            sim_avg_scr_cycles, sim_avg_obj_cycles,
            sim_draw_pct, sim_idle_pct, sim_scr_draw_pct, sim_obj_draw_pct,
            sim_avg_overlap_cycles );
    end
end
endtask

always @(posedge clk) begin
    if( rst ) begin
        sim_frame_num         = 0;
        sim_avg_line_cycles   = 0.0;
        sim_avg_scr_cycles    = 0.0;
        sim_avg_obj_cycles    = 0.0;
        sim_avg_draw_cycles   = 0.0;
        sim_avg_nondraw_cycles= 0.0;
        sim_avg_overlap_cycles= 0.0;
        sim_draw_pct          = 0.0;
        sim_idle_pct          = 0.0;
        sim_scr_draw_pct      = 0.0;
        sim_obj_draw_pct      = 0.0;
        sim_busy_l            = 1'b0;
        sim_scan_v_l          = 9'd0;
        sim_reset_frame();
        sim_reset_line();
    end else begin
        if( busy && !sim_busy_l ) begin
            sim_reset_frame();
            sim_reset_line();
        end else if( busy && scan_v != sim_scan_v_l ) begin
            sim_commit_line();
            sim_reset_line();
        end else if( !busy && sim_busy_l ) begin
            sim_commit_line();
            sim_report_frame();
            sim_frame_num = sim_frame_num + 1;
            sim_reset_frame();
            sim_reset_line();
        end

        if( busy ) begin
            sim_line_cycles = sim_line_cycles + 1;
            if( scr_busy ) sim_line_scr_cycles = sim_line_scr_cycles + 1;
            if( obj_busy ) sim_line_obj_cycles = sim_line_obj_cycles + 1;
            if( draw_busy ) sim_line_draw_cycles = sim_line_draw_cycles + 1;
            if( scr_busy && obj_busy ) sim_line_overlap_cycles = sim_line_overlap_cycles + 1;
        end

        sim_busy_l   = busy;
        sim_scan_v_l = scan_v;
end
end
`endif
`endif


always @(posedge clk) begin
    if( rst ) begin
        ln_vs_l      <= 1'b0;
        scan_v       <= 9'd0;
        scn_vaddr    <= 11'd0;
        obj_draw     <= 1'b0;
        scr_draw     <= 1'b0;
        cmd          <= {CMDW{1'b0}};
        line_done    <= 1'b0;
        busy         <= 1'b0;
        st           <= ST_IDLE;
        entry        <= 10'd0;
        word1        <= 1'b0;
        { tag0_ok, tag1_ok, tag2_ok, chk_ok } <= 4'd0;
        { tag0_w1, tag1_w1, tag2_w1 }         <= 3'd0;
        { tag0_entry, tag1_entry, tag2_entry, chk_entry } <= 36'd0;
        chk_visible  <= 1'b0;
        chk_tilemap  <= 1'b0;
        data_w2      <= 32'd0;
        data_tilemap <= 1'b0;
        data_height  <= 8'd0;
        chk_w1       <= 32'd0;
        chk_w2       <= 32'd0;
        cmd_w0       <= 32'd0;
        last_line_l  <= 9'd0;
    end else begin
        obj_draw  <= 1'b0;
        scr_draw  <= 1'b0;
        line_done <= 1'b0;

        tag0_ok <= 1'b0;
        { tag2_ok, tag2_w1, tag2_entry } <= { tag1_ok, tag1_w1, tag1_entry };
        { tag1_ok, tag1_w1, tag1_entry } <= { tag0_ok, tag0_w1, tag0_entry };
        chk_ok  <= tag2_ok & tag2_w1;
        if( tag2_ok && !tag2_w1 ) begin
            data_w2      <= scn_vdata;
            data_tilemap <= scn_vdata[1:0] == IS_TILEMAP;
            data_height  <= { 1'b0, scn_vdata[30:24] } + 8'd1;
        end
        if( tag2_ok &&  tag2_w1 ) begin
            chk_entry   <= tag2_entry;
            chk_w1      <= scn_vdata;
            chk_w2      <= data_w2;
            chk_tilemap <= data_tilemap;
            chk_visible <= data_tilemap ? check_tilemap_visible(scan_v, scn_vdata[9:0], data_height) :
                                          check_sprite_visible (scan_v, scn_vdata[9:0], data_height);
        end

        case( st )
            ST_IDLE: begin
                busy    <= 1'b0;
                ln_vs_l <= ln_vs;
                if( ln_vs && !ln_vs_l ) begin
                    busy        <= 1'b1;
                    scan_v      <= 9'd0;
                    last_line_l <= last_line;
                    restart_scan(10'd0);
                    st          <= ST_SCAN;
                end
            end

            ST_SCAN: begin
                if( rd_ok ) begin
                    scn_vaddr  <= { entry[8:0], word1 ? 2'd1 : 2'd2 };
                    tag0_ok    <= 1'b1;
                    tag0_w1    <= word1;
                    tag0_entry <= entry[8:0];
                    word1      <= ~word1;
                    if( word1 ) entry <= entry + 10'd1;
                end
                if( chk_hit ) begin
                    scn_vaddr <= { chk_entry, 2'd0 };
                    restart_scan( { 1'b0, chk_entry } + 10'd1 );
                    st        <= ST_W0_REQ;
                end else if( !rd_ok && !pipe_busy ) begin
                    st <= ST_LINE_DONE;
                end
            end

            ST_W0_REQ:  st <= ST_W0_WAIT;
            ST_W0_WAIT: st <= ST_W0;

            ST_W0: begin
                cmd_w0 <= scn_vdata;
                if( draw_busy ) begin
                    st <= ST_WAIT_DRAW;
                end else begin
                    cmd      <= { chk_w2, chk_w1, scn_vdata };
                    scr_draw <=  chk_tilemap;
                    obj_draw <= ~chk_tilemap;
                    st       <= ST_SCAN;
                end
            end

            ST_WAIT_DRAW: if( !draw_busy ) begin
                cmd      <= { chk_w2, chk_w1, cmd_w0 };
                scr_draw <=  chk_tilemap;
                obj_draw <= ~chk_tilemap;
                st       <= ST_SCAN;
            end

            ST_LINE_DONE: if( !draw_busy && !xfer_busy ) begin
                line_done <= 1'b1;
                if( scan_v == last_line_l ) begin
                    st        <= ST_IDLE;
                end else begin
                    scan_v <= scan_v + 9'd1;
                    restart_scan(10'd0);
                    st     <= ST_SCAN;
                end
            end

            default: st <= ST_IDLE;
        endcase
    end
end

endmodule
