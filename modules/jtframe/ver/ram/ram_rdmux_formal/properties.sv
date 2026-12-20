bind jtframe_ram_rdmux f_ram_rdmux_properties u_properties(.*);

module f_ram_rdmux_properties(
    input clk, cs_a, cs_b, ok_a, ok_b,
    input [9:0] addr, addr_a, addr_b,
    input [7:0] data, douta, doutb
);

reg port_a = 0;
reg [1:0] valid = 0;

always @(posedge clk) begin
    port_a <= !port_a;
    valid <= {valid[0],1'b1};
    assert(addr == (port_a ? addr_a : addr_b));
    if (valid[0]) assert(!(ok_a && ok_b));
    if (valid == 1) assert(!ok_a && !ok_b);
    if (valid[1]) begin
        assert(ok_a == (port_a && $past(cs_a,2) && $past(cs_a) &&
            cs_a && $past(addr_a,2) == addr_a));
        assert(ok_b == (!port_a && $past(cs_b,2) && $past(cs_b) &&
            cs_b && $past(addr_b,2) == addr_b));
        if (ok_a) assert(douta == $past(data));
        if (ok_b) assert(doutb == $past(data));
        cover(ok_a && $past(ok_b));
        cover(!ok_a && port_a && $past(cs_a) && !$past(cs_a,2));
    end
end

endmodule
