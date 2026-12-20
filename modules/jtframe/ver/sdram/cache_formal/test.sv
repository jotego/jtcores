/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module test(input clk);

localparam STORE=0, HIT=1, EVICT=2, RELOAD=3, UPDATE=4, CLEAN=5,
           DROP=6, REFILL=7, FINISH=8;

(* anyconst *) reg [255:0] original;
(* anyconst *) reg [3:0] target;
(* anyconst *) reg [2:0] probe;
(* anyconst *) reg [15:0] first, second;
(* anyconst *) reg [1:0] mask1, mask2;
reg [255:0] backing, shadow;
reg [6:0] cycle = 0;
reg [3:0] phase = STORE;
reg issued = 0;
reg [2:0] fills = 0, writebacks = 0;
wire rst = cycle == 0;
wire launch = cycle >= 3 && !issued && phase != FINISH;
wire store = phase == STORE || phase == UPDATE;
wire flush = launch && phase == CLEAN;
wire invalidate = launch && phase == DROP;
wire rd = launch && !store && !flush && !invalidate;
wire wr = launch && store;
wire [3:0] addr = phase == EVICT ? {~target[3],probe} :
                  phase == HIT ? {target[3],probe} : target;
wire [15:0] din = phase == STORE ? first : second;
wire [1:0] wdsn = phase == STORE ? mask1 : mask2;
wire [15:0] dout, ext_dout;
wire [3:0] ext_addr;
wire ok, flush_done, invalidate_done, ext_rd, ext_wr;

reg [3:0] beat = 0;
reg writing = 0, line = 0;
wire ack = beat == 0 && (ext_rd || ext_wr);
wire valid = !writing && beat >= 3;
wire ready = writing ? beat == 8 : beat == 10;
wire dst = valid && beat == 3;
wire [2:0] index = beat[2:0] - 3'd3;
wire [15:0] ext_din = backing[16*{line,index}+:16];
wire [3:0] write_addr = {beat == 0 ? ext_addr[3] : line,beat[2:0]};

always @(posedge clk) begin
    cycle <= cycle + 1'd1;
    if (rst) begin
        backing <= original;
        shadow <= original;
    end else begin
        if (ack) begin
            if (ext_wr) writebacks <= writebacks + 1'd1;
            else fills <= fills + 1'd1;
            assert(ext_rd != ext_wr);
            assert(ext_addr[2:0] == 0);
            assert(phase != HIT && phase != UPDATE);
            assert(ext_addr[3] == (ext_wr ? target[3] : addr[3]));
            writing <= ext_wr;
            line <= ext_addr[3];
            beat <= 1;
        end else if (beat != 0) beat <= ready ? 0 : beat + 1'd1;
        if ((ack && ext_wr) || (writing && beat != 0 && !ready)) begin
            assert(ext_dout == shadow[16*write_addr+:16]);
            backing[16*write_addr+:16] <= ext_dout;
        end
        if (launch) issued <= 1;
        if (ok || flush_done || invalidate_done) begin
            assert(issued);
            assert(flush_done == (phase == CLEAN));
            assert(invalidate_done == (phase == DROP));
            assert(ok == (phase != CLEAN && phase != DROP));
            if (store) begin
                if (!wdsn[0]) shadow[16*addr+:8] <= din[7:0];
                if (!wdsn[1]) shadow[16*addr+8+:8] <= din[15:8];
            end else if (ok) assert(dout == shadow[16*addr+:16]);
            if (phase == CLEAN || phase == EVICT) assert(backing == shadow);
            issued <= 0;
            phase <= phase + 1'd1;
        end
        if (cycle == 109) begin
            assert(phase == FINISH);
            assert(fills == 4 && writebacks == 2);
        end
        cover(phase == FINISH && mask1 == 1 && mask2 == 2 && target[2:0] == probe &&
              first != second && backing != original);
    end
end

jtframe_cache #(
    .BLOCKS  ( 1  ),
    .BLKSIZE ( 16 ),
    .AW      ( 5  ),
    .EW      ( 5  ),
    .DW      ( 16 )
) uut(
    .clk             ( clk             ),
    .rst             ( rst             ),
    .addr            ( addr            ),
    .din             ( din             ),
    .dout            ( dout            ),
    .rd              ( rd              ),
    .wr              ( wr              ),
    .wdsn            ( wdsn            ),
    .ok              ( ok              ),
    .flush           ( flush           ),
    .flushing        (                 ),
    .flush_done      ( flush_done      ),
    .invalidate      ( invalidate      ),
    .invalidating    (                 ),
    .invalidate_done ( invalidate_done ),
    .ext_addr        ( ext_addr        ),
    .ext_rd          ( ext_rd          ),
    .ext_wr          ( ext_wr          ),
    .ext_din         ( ext_din         ),
    .ext_dout        ( ext_dout        ),
    .ext_ack         ( ack             ),
    .ext_dst         ( dst             ),
    .ext_dok         ( valid           ),
    .ext_rdy         ( ready           )
);

endmodule
