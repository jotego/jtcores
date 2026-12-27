bind jtframe_tilemap jtframe_tilemap_properties u_properties(.*);

module jtframe_tilemap_properties(
    input clk, rst, pxl_cen, flip, blankn, hflip, vflip, rom_ok, rom_cs,
    input [8:0] hdump, vdump,
    input [11:0] code,
    input [3:0] pal, nx_pal, cur_pal,
    input [31:0] rom_data, pxl_data,
    input [14:0] rom_addr,
    input [9:0] vram_addr,
    input [7:0] pxl,
    input nx_hf, hflip_g, heff_l
);

reg seen = 0;
wire [7:0] x = hdump[7:0] ^ {8{flip}};
wire [7:0] y = vdump[7:0] ^ {8{flip}};
wire fetch = pxl_cen && (x[3] != heff_l);
wire [3:0] left = {pxl_data[31],pxl_data[23],pxl_data[15],pxl_data[7]};
wire [3:0] right = {pxl_data[24],pxl_data[16],pxl_data[8],pxl_data[0]};

always @(posedge clk) begin
    seen <= 1;
    if (!seen) assume(rst);
    assert(vram_addr == {y[7:3],x[7:3]});
    assert(pxl == {cur_pal,hflip_g ? right : left});
    if (seen) begin
        if ($past(rst)) assert(!rom_cs && !pxl && !rom_addr);
        else if ($past(fetch)) begin
            assert(rom_addr == $past({code,y[2:0] ^ {3{vflip}}}));
            assert(rom_cs == $past(blankn));
            assert(pxl_data == $past(rom_ok ? rom_data : 32'd0));
            assert({cur_pal,hflip_g} == $past({nx_pal,nx_hf}));
            assert({nx_pal,nx_hf} == $past({pal,hflip}));
        end else begin
            assert($stable({rom_addr,rom_cs,cur_pal,hflip_g,nx_pal,nx_hf}));
            if (!$past(pxl_cen)) assert($stable(pxl_data));
            else assert(pxl_data == $past(hflip_g ? pxl_data >> 1 : pxl_data << 1));
        end
        cover($past(fetch && !rom_ok && !rst && blankn) && !pxl_data);
        cover($past(fetch && rom_ok && !rst && flip && vflip) && hflip_g && pxl != 0);
    end
end

endmodule
