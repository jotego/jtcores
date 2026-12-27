bind jtframe_68kdma f_68kdma_properties u_properties(.*);

module f_68kdma_properties(
    input clk, rst, cpu_BRn, cpu_BGn, cpu_BGACKn, cpu_ASn, cpu_DTACKn,
    input [1:0] dev_br
);

reg valid = 0;
wire grant = !cpu_BRn && !cpu_BGn && cpu_ASn && cpu_DTACKn;

always @(posedge clk) begin
    if (!valid) assume(rst);
    valid <= 1;
    if (valid) begin
        if ($past(rst || !(|dev_br))) assert(cpu_BRn && cpu_BGACKn);
        else begin
            assert(!cpu_BGACKn == $past(!cpu_BGACKn || grant));
            if ($past(!cpu_BGACKn)) assert(cpu_BRn);
            if ($past(cpu_BGACKn && (cpu_BGn || !cpu_BRn))) assert(!cpu_BRn);
        end
        cover(!cpu_BRn && cpu_BGACKn && !(|dev_br) && !cpu_BGn);
        cover(!cpu_BGACKn && $past(dev_br == 2) && dev_br == 1);
    end
end

endmodule
