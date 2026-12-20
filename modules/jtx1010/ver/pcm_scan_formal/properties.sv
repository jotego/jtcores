bind jtx1010_pcm jtx1010_pcm_properties u_properties(.*);

module jtx1010_pcm_properties(
    input clk, cen, up, rom_cs,
    input [3:0] ch,
    input [4:0] st,
    input [7:0] cfg, cfg_data, delta, start,
    input [8:0] finish,
    input [15:0] keyon,
    input [19:0] rom_addr,
    input [23:0] cur, nx_cur
);

reg seen = 0;
wire [20:0] address = {1'b0,start,12'b0} + cur[23:4];
wire end_pcm = !cfg[1] && address[20:12] >= finish;
wire [15:0] channel = 16'd1 << ch;

always @(posedge clk) begin
    seen <= 1;
    if (!seen) assume(st == 0);
    if (seen) begin
        assert({ch,st} == $past({ch,st}) + $past(cen));
        if (!$past(cen)) assert($stable({cfg,keyon,rom_addr,rom_cs,nx_cur}));
        else begin
            if ($past(st == 0)) assert(cfg == $past(cfg_data));
            if ($past(st == 7)) assert(up == $past(cfg[0]));
            if ($past(st == 11)) assert(rom_addr == $past(address[19:0]));
            if ($past(st == 12)) assert(cfg[0] == $past(cfg[0] && !end_pcm));
            if ($past(st == 13)) assert(rom_cs == $past(cfg[0] && !cfg[1]));
            if ($past(st == 14))
                assert(nx_cur == $past(cfg[0] && !cfg[1] ? cur + delta : 24'd0));
            if ($past(st == 24)) begin
                assert((keyon & ~channel) == ($past(keyon) & ~channel));
                assert(keyon[ch] == $past(cfg[0]));
            end else assert($stable(keyon));
            if ($past(st == 25)) assert(!rom_cs);
        end
        cover(cen && st == 12 && cfg[1:0] == 3 && address[20:12] >= finish);
        cover(cen && st == 12 && cfg[1:0] == 1 && address[20]);
    end
end

endmodule
