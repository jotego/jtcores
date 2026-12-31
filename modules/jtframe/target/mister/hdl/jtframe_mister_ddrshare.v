/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-12-2026 */

module jtframe_mister_ddrshare #(parameter
    QUIET = 8,
    GUARD = 128,
    TW    = 14
)(
    input              rst,
    input              clk,
    input              lhbl,
    input              game_rst,

    input       [ 7:0] game_burstcnt,
    input       [28:0] game_addr,
    input              game_rd,
    input              game_we,
    input       [ 7:0] game_be,
    input       [63:0] game_din,
    output             game_busy,
    input              dout_ready,

    input              cap_lock,
    input       [ 7:0] cap_burstcnt,
    input       [28:0] cap_addr,
    input              cap_we,
    input       [ 7:0] cap_be,
    input       [63:0] cap_din,
    output             cap_busy,

    output             ddr_lock,
    input              ddr_busy,
    output      [ 7:0] ddr_burstcnt,
    output      [28:0] ddr_addr,
    output             ddr_rd,
    output             ddr_we,
    output      [ 7:0] ddr_be,
    output      [63:0] ddr_din
);

reg          own, lhbl_l, near;
reg  [  7:0] wr_left=0;
reg  [  8:0] rd_left=0;
reg  [  3:0] quiet;
reg  [TW-1:0] tcnt, active;
wire [TW:0]  ahead   = {1'b0,tcnt} + GUARD[TW:0];
wire         game_wr_ok = game_we && !game_busy;
wire         game_rd_ok = game_rd && !game_busy;
wire         idle    = !game_rd && !game_we && wr_left==0 && rd_left==0;
wire         can_own = quiet==QUIET[3:0] && idle && !near;

assign game_busy    = ddr_busy |  own;
assign cap_busy     = ddr_busy | ~own;
assign ddr_lock     = own & cap_lock;
assign ddr_burstcnt = own ? cap_burstcnt : game_burstcnt;
assign ddr_addr     = own ? cap_addr     : game_addr;
assign ddr_rd       = own ? 1'b0         : game_rd;
assign ddr_we       = own ? cap_we       : game_we;
assign ddr_be       = own ? cap_be       : game_be;
assign ddr_din      = own ? cap_din      : game_din;

always @(posedge clk) begin
    if( rst ) begin
        lhbl_l <= 0;
        near   <= 1;
        tcnt   <= 0;
        active <= 0;
    end else begin
        lhbl_l <= lhbl;
        if( lhbl!=lhbl_l )  tcnt <= 0;
        else if( !(&tcnt) ) tcnt <= tcnt + 1'd1;
        if( !lhbl && lhbl_l ) active <= tcnt;
        near <= lhbl ? ahead >= {1'b0,active} && {1'b0,tcnt} <= {1'b0,active} + GUARD[TW:0] :
                       lhbl_l || tcnt < GUARD[TW-1:0];
    end
end

always @(posedge clk) begin
    if( rst ) begin
        own     <= 0;
        quiet   <= 0;
    end else begin
        if( !idle || own )              quiet <= 0;
        else if( quiet!=QUIET[3:0] )    quiet <= quiet + 1'd1;
        if( own ) own <= cap_lock;
        else      own <= cap_lock && can_own;
    end
end

always @(posedge clk) begin
    if( game_rst ) begin
        wr_left <= 0;
        rd_left <= 0;
    end else begin
        if( game_wr_ok ) wr_left <= wr_left==0 ? game_burstcnt-8'd1 : wr_left-8'd1;
        case( { game_rd_ok, dout_ready && rd_left!=0 } )
            2'b10: rd_left <= rd_left + {1'b0,game_burstcnt};
            2'b01: rd_left <= rd_left - 9'd1;
            2'b11: rd_left <= rd_left + {1'b0,game_burstcnt} - 9'd1;
            default:;
        endcase
    end
end

endmodule
