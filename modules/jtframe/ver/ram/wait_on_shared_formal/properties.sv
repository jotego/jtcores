bind jtframe_wait_on_shared f_wait_on_shared_properties u_properties(.*);

module f_wait_on_shared_properties(
    input clk, rst, mreq, sreq, mwait, swait
);

reg valid = 0;
reg sub_owned = 0;

always @(posedge clk) begin
    if (!valid) assume(rst);
    valid <= 1;
    if (rst || !sreq) sub_owned <= 0;
    else if (!mreq) sub_owned <= 1;
    if (valid) begin
        assert(!(mwait && swait));
        if ($past(rst || !mreq || !sreq)) assert(!mwait && !swait);
        else begin
            assert(mwait == sub_owned);
            assert(swait == !sub_owned);
        end
        cover(mwait && $past(mwait));
        cover(swait && $past(swait));
    end
end

endmodule
