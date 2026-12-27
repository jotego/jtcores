bind jtoutrun_pcm f_pcm_properties u_properties(.*);

module f_pcm_properties(
    input clk, rst, cen, cpu_cs, cpu_rnw, cfg_ram_we, wr_en, was_enb,
    input [3:0] st, cur_ch,
    input [7:0] cpu_addr,
    input [8:0] cfg_ram_addr
);

reg valid = 0;
reg [2:0] pending = 0;
wire write = cpu_cs && !cpu_rnw;
wire control = write && cpu_addr == {1'b1,cur_ch,3'd6};
wire middle  = write && cpu_addr == {1'b1,cur_ch,3'd4};
wire high    = write && cpu_addr == {1'b1,cur_ch,3'd5};

always @(posedge clk) begin
    if (!valid) assume(rst);
    valid <= 1;
    if (rst || (st == 15 && cen)) pending <= 0;
    else begin
        if (st == 0 && cen) pending[0] <= control || $past(!rst && st == 0 && control);
        if (st == 2 && cen) pending[1] <= middle || $past(st == 2 && middle);
        if (st == 3 && cen) pending[2] <= high || $past(st == 3 && high);
        if (st > 0 && control) pending[0] <= 1;
        if (st > 2 && middle)  pending[1] <= 1;
        if (st > 3 && high)    pending[2] <= 1;
    end
    if (valid && !rst) begin
        if (write && cfg_ram_addr == {1'b0,cpu_addr}) assert(!cfg_ram_we);
        if (st == 8) begin
            assert(cfg_ram_we == (wr_en && !pending[0] && !control));
            cover(wr_en && pending[0] && !control && !was_enb);
            cover(wr_en && pending[0] && !control && was_enb);
            cover(cfg_ram_we);
        end
        if (st == 10) assert(cfg_ram_we == (!was_enb && !pending[1] && !middle));
        if (st == 11) assert(cfg_ram_we == (!was_enb && !pending[2] && !high));
    end
end

endmodule
