bind jtframe_draw f_draw_properties u_properties(.*);

module f_draw_properties(
    input clk, rst, draw, busy, rom_ok, rom_cs, hz_keep, buf_we, hflip,
    input [1:0] trunc,
    input [5:0] hzoom,
    input [8:0] xpos, buf_addr
);

reg valid = 0;
reg [5:0] remaining;
reg [8:0] next_addr;
reg waiting;
wire [5:0] width = trunc == 3 ? 6'd4 : trunc == 2 ? 6'd8 : 6'd16;
wire [5:0] length = hzoom == 8 ? width << 1 : width;

always @(posedge clk) begin
    if (!valid) assume(rst);
    valid <= 1;
    if (rst) begin
        remaining <= 0;
        waiting <= 0;
    end else if (!busy && draw) begin
        assume(!hz_keep);
        assume(hzoom == 8 || hzoom == 16 || hzoom == 0);
        remaining <= length;
        next_addr <= xpos;
        waiting <= 1;
    end else if (busy) begin
        assume($stable(trunc) && $stable(hzoom) && $stable(hflip));
        if (waiting) begin
            assert(rom_cs);
            if (rom_ok) waiting <= 0;
        end else begin
            remaining <= remaining - 1'd1;
            next_addr <= next_addr + 1'd1;
            if (remaining == (length >> 1) + 1 && !trunc[1]) waiting <= 1;
        end
    end
    if (valid) begin
        assert(busy == (remaining != 0));
        assert(buf_we == (busy && !waiting));
        if (buf_we) assert(buf_addr == next_addr);
        cover(!busy && $past(!rst && buf_we && hzoom == 8 && trunc == 3));
        cover(!busy && $past(!rst && buf_we && hzoom == 8 && trunc == 2));
        cover(!busy && $past(!rst && buf_we && hzoom == 8 && trunc == 0));
    end
end

endmodule
