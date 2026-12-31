/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-12-2026 */

module jtframe_mister_ddrsteady #(parameter
    LATENCY = 192,
    CW      = 9,
    RW      = 8
)(
    input              clk,
    input              steady,

    input       [ 7:0] game_burstcnt,
    input       [28:0] game_addr,
    input              game_rd,
    input              game_we,
    input       [ 7:0] game_be,
    input       [63:0] game_din,
    output             game_busy,
    output      [63:0] game_dout,
    output             game_dout_ready,

    output      [ 7:0] ddr_burstcnt,
    output      [28:0] ddr_addr,
    output             ddr_rd,
    output             ddr_we,
    output      [ 7:0] ddr_be,
    output      [63:0] ddr_din,
    input              ddr_busy,
    input       [63:0] ddr_dout,
    input              ddr_dout_ready
);

localparam DW = 1+8+29+8+64;

reg  [CW:0] cw=0, cwl=0, cr=0;
reg  [RW:0] rw=0, rwl=0, rr=0;
reg  [15:0] tcnt=0;
reg  [ 8:0] rd_left=0;
reg  [ 7:0] wr_left=0;
reg         on=0;

wire [CW:0]   cr_nx, cused;
wire [RW:0]   rr_nx;
wire [DW-1:0] cq;
wire [63:0]   rq;
wire [ 7:0]   q_burstcnt, q_be;
wire [28:0]   q_addr;
wire [63:0]   q_din;
wire          full, push, pop, cvalid, rvalid, q_rd, timeup, idle, rd_ok, wr_ok, rpush, rpop;

assign idle   = !game_rd && !game_we && rd_left==0 && wr_left==0 && cr==cw && cr==cwl;
assign rd_ok  = game_rd & ~game_busy;
assign wr_ok  = game_we & ~game_busy;

assign cused  = cw-cr;
assign full   = cused >= {1'b0,{CW-1{1'b1}},1'b0};
assign push   = on & (rd_ok | wr_ok);
assign cvalid = cr!=cwl;
assign pop    = cvalid & ~ddr_busy;
assign cr_nx  = cr + {{CW{1'b0}},pop};
assign { q_rd, q_burstcnt, q_addr, q_be, q_din } = cq;

assign timeup = tcnt==LATENCY[15:0];
assign rvalid = rr!=rwl;
assign rpush  = on & ddr_dout_ready & (rd_left!=0);
assign rpop   = (rd_left!=0) & timeup & rvalid;
assign rr_nx  = rr + {{RW{1'b0}},rpop};

assign game_busy       = on ? full | (game_rd & (rd_left!=0)) : ddr_busy;
assign game_dout       = on ? rq   : ddr_dout;
assign game_dout_ready = on ? rpop : ddr_dout_ready;
assign ddr_burstcnt    = on ? q_burstcnt      : game_burstcnt;
assign ddr_addr        = on ? q_addr          : game_addr;
assign ddr_be          = on ? q_be            : game_be;
assign ddr_din         = on ? q_din           : game_din;
assign ddr_rd          = on ? cvalid &  q_rd  : game_rd;
assign ddr_we          = on ? cvalid & ~q_rd  : game_we;

always @(posedge clk) begin
    if( idle ) on <= steady;
    cw  <= cw + {{CW{1'b0}},push};
    cwl <= cw;
    cr  <= cr_nx;
    rw  <= rw + {{RW{1'b0}},rpush};
    rwl <= rw;
    rr  <= rr_nx;
    if( rd_ok )        tcnt <= 0;
    else if( !timeup ) tcnt <= tcnt + 1'd1;
    if( wr_ok ) wr_left <= wr_left==0 ? game_burstcnt-8'd1 : wr_left-8'd1;
    case( { rd_ok, game_dout_ready && rd_left!=0 } )
        2'b10: rd_left <= rd_left + {1'b0,game_burstcnt};
        2'b01: rd_left <= rd_left - 9'd1;
        2'b11: rd_left <= rd_left + {1'b0,game_burstcnt} - 9'd1;
        default:;
    endcase
end

jtframe_dual_ram #(.DW(DW),.AW(CW)) u_cmd(
    .clk0   ( clk           ),
    .data0  ( { game_rd, game_burstcnt, game_addr, game_be, game_din } ),
    .addr0  ( cw[CW-1:0]    ),
    .we0    ( push          ),
    .q0     (               ),
    .clk1   ( clk           ),
    .data1  ( {DW{1'b0}}    ),
    .addr1  ( cr_nx[CW-1:0] ),
    .we1    ( 1'b0          ),
    .q1     ( cq            )
);

jtframe_dual_ram #(.DW(64),.AW(RW)) u_data(
    .clk0   ( clk            ),
    .data0  ( ddr_dout       ),
    .addr0  ( rw[RW-1:0]     ),
    .we0    ( rpush          ),
    .q0     (                ),
    .clk1   ( clk            ),
    .data1  ( 64'd0          ),
    .addr1  ( rr_nx[RW-1:0]  ),
    .we1    ( 1'b0           ),
    .q1     ( rq             )
);

endmodule
