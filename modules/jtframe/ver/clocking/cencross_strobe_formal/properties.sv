bind jtframe_cencross_strobe f_cencross_strobe_properties u_properties(.*);

module f_cencross_strobe_properties(
    input clk, rst, cen, stin, stout
);

reg valid = 0;
reg pending = 0;

always @(posedge clk) begin
    if (!valid) assume(rst);
    valid <= 1;
    if (rst || cen) pending <= 0;
    else if (stin && ($past(rst) || !$past(stin))) pending <= 1;
    if (valid) begin
        if ($past(rst)) assert(!stout);
        else if (!$past(cen)) assert($stable(stout));
        else assert(stout == ($past(pending) ||
            ($past(stin) && ($past(rst,2) || !$past(stin,2)))));
        cover(stout && cen && $past(cen) && !$past(rst));
        cover(pending && cen && stout);
    end
end

endmodule
