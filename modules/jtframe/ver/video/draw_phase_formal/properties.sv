bind jtframe_draw jtframe_draw_properties #(.ENLARGE(ZENLARGE), .W(ZW), .I(ZI)) u_properties(.hz_cnt(hz_cnt), .*);

module jtframe_draw_properties #(parameter ENLARGE=1, W=6, I=4)(
    input clk, rst, busy, draw, rom_cs, rom_ok, hflip, hz_keep, readon, moveon, buf_we,
    input [3:0] cnt,
    input [W-1:0] hzoom,
    input [W:0] hz_cnt,
    input [8:0] xpos, buf_addr,
    input [31:0] pxl_data, rom_data,
    input [3:0] pxl
);

reg seen = 0;
reg finished = 0, continued = 0;
wire rendering = busy && !cnt[3];
localparam UNIT = 1 << I;
wire normal = hzoom == 0 || hzoom == UNIT;
wire consume = normal || hz_cnt >= UNIT;
wire advance = normal || hz_cnt < 2*UNIT;
wire [W+1:0] phase = {1'b0,hz_cnt} + (hz_cnt < 2*UNIT ? hzoom : 0)
                   - (hz_cnt >= UNIT ? UNIT : 0);
wire [W:0] reduced = {1'b1,hz_cnt[W-1:0]} - hzoom;
wire [3:0] first = {pxl_data[24],pxl_data[16],pxl_data[8],pxl_data[0]};
wire [3:0] last = {pxl_data[31],pxl_data[23],pxl_data[15],pxl_data[7]};

always @(posedge clk) begin
    if (!seen) assume(rst);
    seen <= 1;
    if (rst) begin
        finished <= 0;
        continued <= 0;
    end else if (!busy && draw) begin
        continued <= hz_keep && finished;
        finished <= 0;
    end else if (rendering) finished <= 1;
    if (busy && !rst && seen) assume($stable({hflip,hzoom}));
    if (seen && !$past(rst)) begin
        assert(buf_we == rendering);
        if ($past(!busy && draw)) begin
            assert(busy && rom_cs && cnt == 8);
            if ($past(hz_keep)) assert($stable({buf_addr,hz_cnt}));
            else begin
                assert(buf_addr == $past(xpos));
                assert(hz_cnt == (ENLARGE ? $past(hzoom) : {W{1'b1}}));
            end
        end
        if ($past(busy && cnt[3])) begin
            assert($stable({buf_addr,hz_cnt}));
            if ($past(rom_ok && rom_cs)) assert(pxl_data == $past(rom_data));
            else assert($stable({pxl_data,cnt,busy}));
        end
        if ($past(rendering)) begin
            if (ENLARGE) begin
                assert($past(readon == consume && moveon == advance));
                assert(hz_cnt == $past(phase));
            end else begin
                assert($past(readon && moveon == reduced[W]));
                assert(hz_cnt == $past(reduced[W-1:0]));
            end
            assert(buf_addr == $past(buf_addr) + $past(moveon));
            if (!$past(readon)) assert($stable({cnt,pxl_data,busy}));
            else assert(pxl_data == $past(hflip ? pxl_data << 1 : pxl_data >> 1));
        end
        if (rendering) assert(pxl == (hflip ? last : first));
        cover(rendering && hflip && hzoom == UNIT-5 && continued && buf_addr != xpos);
        cover(rendering && !moveon && hzoom > (1<<W)-UNIT);
    end
end

endmodule
