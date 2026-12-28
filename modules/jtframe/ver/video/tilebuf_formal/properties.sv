bind jtframe_tilebuf jtframe_tilebuf_properties u_properties(.*);

module jtframe_tilebuf_properties(
    input clk, rst, pxl2_cen, rom_ok, we, scan_cen, done, line,
    input [7:0] hscan, vscan, hdump, vdump
);

reg seen = 0;
wire advance = pxl2_cen && rom_ok;
wire boundary = hdump == 8'hff;

always @(posedge clk) begin
    seen <= 1;
    if (!seen) assume(rst);
    assert(scan_cen == advance);
    assert(we == (advance && !done));
    if (seen) begin
        if ($past(rst)) assert(!line && !done && !hscan && !vscan);
        else begin
            assert(vscan == $past(vdump) + 1'd1);
            assert((line != $past(line)) == $past(boundary && done));
            if ($past(boundary)) assert(&hscan && !done);
            else if ($past(advance && !done)) begin
                assert(hscan == $past(hscan) + 1'd1);
                assert(done == (&hscan));
            end else assert($stable({done,hscan}));
        end
        cover($past(!rst && !rom_ok && !boundary && !done) && advance);
        cover($past(!rst && boundary && !done) && !we);
        cover(line && !$past(line));
    end
end

endmodule
