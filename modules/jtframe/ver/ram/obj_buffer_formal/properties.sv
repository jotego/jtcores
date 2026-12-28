bind jtframe_obj_buffer_rd jtframe_obj_buffer_rd_properties #(
    .KEEP    ( KEEP_OLD            )
) u_properties(
    .sh0     ( gen_shadow.sh0_wemx ),
    .sh1     ( gen_shadow.sh1_wemx ),
    .sh_addr ( gen_shadow.sh_wa    ),
    .*
);

module jtframe_obj_buffer_rd_properties #(parameter KEEP=0)(
    input clk, LHBL, flip, we, rd, line, last_LHBL, new_we, delete_we,
    input [3:0] wr_addr, wr_af,
    input [7:0] wr_data, rd_data, dump_data,
    input [6:0] old,
    input sh0, sh1,
    input [3:0] sh_addr
);

reg [1:0] seen = 0;
wire shade = wr_data[7] && wr_data[3:0] == 15;
wire opaque = we && wr_data[3:0] != 0 && !shade;
reg [4:0] previous;
wire paint = opaque && (!KEEP || (previous == {line,wr_af} && old[3:0] == 0));
wire shadow_write = (we && shade) || (paint && !wr_data[7]);

always @(posedge clk) begin
    seen <= {seen[0],1'b1};
    assert(wr_af == (flip ? ~wr_addr : wr_addr));
    previous <= {line,wr_af};
    if (seen[0]) assert(new_we == paint);
    if (seen[1]) begin
        assert((line != $past(line)) == $past(last_LHBL && !LHBL));
        assert(sh0 == $past(line && shadow_write));
        assert(sh1 == $past(!line && shadow_write));
        if (sh0 || sh1) assert(sh_addr == $past(wr_af));
        if ($past(delete_we)) assert(rd_data == $past(dump_data));
        else assert($stable(rd_data));
        cover(sh0 && !line && $past(shade && we));
        cover(sh1 && line && $past(paint && !wr_data[7]));
        cover(opaque && new_we != KEEP && old[3:0] != 0 && previous == {line,wr_af});
        cover(opaque && new_we != KEEP && old[3:0] == 0 && previous != {line,wr_af});
    end
    if (seen[1]) assert(delete_we == ($past(rd,2) && !$past(rd)));
end

endmodule
