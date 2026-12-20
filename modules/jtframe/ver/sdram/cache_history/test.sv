module test #(parameter BIT=0)(
    input clk, issue, store, clean, grant,
    input [3:0] addr,
    input [15:0] din, noise,
    input [1:0] wdsn
);

(* anyconst *) reg [3:0] watch_addr;
(* anyconst *) reg initial_bit;
reg backing, expected;
reg rst = 1, active = 0, pending = 0;
reg [3:0] request;
reg saved_bit, modify, reading, cleaning;
wire launch = active && !pending && issue;
wire flush = launch && clean;
wire rd = launch && !clean && !store;
wire wr = launch && !clean && store;
wire invalidate = 0;
wire [15:0] dout, ext_dout;
wire [3:0] ext_addr;
wire ok, flush_done, invalidate_done, ext_rd, ext_wr;

reg [3:0] beat = 0;
reg writing = 0, line;
wire ack = beat == 0 && (ext_rd || ext_wr) && grant;
wire valid = !writing && beat >= 3;
wire ready = writing ? beat == 8 : beat == 10;
wire dst = valid && beat == 3;
wire [2:0] index = beat[2:0] - 3'd3;
reg [15:0] ext_din;
always @* begin
    ext_din = noise;
    if ({line,index} == watch_addr) ext_din[BIT] = backing;
end
wire [3:0] write_addr = {beat == 0 ? ext_addr[3] : line,beat[2:0]};
wire transfer = (ack && ext_wr) || (writing && beat != 0 && !ready);
reg changed = 0, evicted = 0, delayed = 0;

always @(posedge clk) begin
    rst <= 0;
    active <= !rst;
    if (rst) begin
        backing <= initial_bit;
        expected <= initial_bit;
    end else begin
        if (ack) begin
            assert(ext_rd != ext_wr);
            assert(ext_addr[2:0] == 0);
            writing <= ext_wr;
            line <= ext_addr[3];
            beat <= 1;
        end else if (beat != 0) beat <= ready ? 0 : beat + 1'd1;
        if (transfer && write_addr == watch_addr) begin
            assert(ext_dout[BIT] == expected);
            backing <= ext_dout[BIT];
            if (changed && !cleaning) evicted <= 1;
        end
        if (launch) begin
            pending <= 1;
            request <= addr;
            reading <= rd;
            cleaning <= flush;
            modify <= wr && !wdsn[BIT/8] && addr == watch_addr;
            saved_bit <= din[BIT];
        end
        if (ok || flush_done) begin
            assert(pending && ok != flush_done && cleaning == flush_done);
            pending <= 0;
            if (modify) begin
                expected <= saved_bit;
                changed <= saved_bit != initial_bit;
            end
            if (reading && request == watch_addr) assert(dout[BIT] == expected);
            if (flush_done) assert(backing == expected);
        end
        if (!beat && ext_rd && !grant) delayed <= 1;
        cover(changed && evicted && delayed && ok && reading && request == watch_addr);
        cover(changed && flush_done);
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
