bind jtx1010 jtx1010_properties u_properties(.*);

module jtx1010_properties(
    input clk, cen, cs, we, cfg_we, up, kon,
    input [12:0] addr,
    input [3:0] ch,
    input [4:0] st,
    input [7:0] cfg_din, cfg
);

reg seen = 0;
reg scanned = 0;
reg wrote = 0;
wire control = cs && we && addr == {6'd0,ch,3'd0};

always @(posedge clk) begin
    seen <= 1;
    if (!seen) assume(st == 0);
    if (cen && st == 31) scanned <= 0;
    if (cen && st == 0) begin
        scanned <= 1;
        wrote <= control || (seen && $past(st == 0 && control));
    end else if (control) wrote <= 1;
    if (scanned && cfg_we) begin
        assert(st == 24 && up && !kon);
        assert(!control && cfg_din == {cfg[7:1],1'b0});
    end
    if (scanned && st == 24) begin
        assert(cfg_we == (up && !kon && !wrote && !control));
        cover(wrote && !control && !kon && up);
        cover(cfg_we);
    end
end

endmodule
