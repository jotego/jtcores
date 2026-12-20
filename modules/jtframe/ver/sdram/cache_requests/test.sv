module test(
    input clk, issue, store, clean, drop, grant,
    input [3:0] next_addr,
    input [15:0] din, ext_din,
    input [1:0] wdsn
);

reg rst = 1, active = 0, pending = 0, cleaning = 0, gap = 0;
reg [3:0] request;
reg reading;
wire launch = active && !pending && !gap && issue;
wire maintenance = active && !cleaning && clean;
wire flush = maintenance && !drop;
wire invalidate = maintenance && drop;
reg dropping;
wire rd = launch ? !store : pending && reading;
wire wr = launch ? store : pending && !reading;
wire [3:0] addr = launch ? next_addr : request;
wire [15:0] dout, ext_dout;
wire [3:0] ext_addr;
wire ok, flush_done, flushing, invalidate_done, ext_rd, ext_wr;

reg [3:0] beat = 0;
reg writing = 0;
wire ack = beat == 0 && (ext_rd || ext_wr) && grant;
wire valid = !writing && beat >= 3;
wire ready = writing ? beat == 8 : beat == 10;
wire dst = valid && beat == 3;

reg [6:0] age = 0;
wire blocked = !beat && (ext_rd || ext_wr) && !grant;
always @(posedge clk) begin
    rst <= 0;
    active <= !rst;
    if (!rst) begin
        if (ack) begin
            writing <= ext_wr;
            beat <= 1;
        end else if (beat != 0) beat <= ready ? 0 : beat + 1'd1;
        gap <= ok;
        if (launch) begin
            pending <= 1;
            request <= next_addr;
            reading <= !store;
        end
        if (maintenance) begin
            cleaning <= 1;
            dropping <= drop;
        end
        if (flush_done || invalidate_done) begin
            assert(cleaning && flush_done != invalidate_done);
            assert(dropping == invalidate_done);
            cleaning <= 0;
        end
        if (ok) begin
            assert(pending);
            pending <= 0;
        end
        if (!pending || ok) age <= 0;
        else if (!blocked) age <= age + 1'd1;
        assert(age < 64);
        cover(flush && pending && beat != 0);
        cover(ok && reading && flushing);
        cover(ok && !reading && cleaning);
        cover(invalidate_done && pending);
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
    .flushing        ( flushing        ),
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
