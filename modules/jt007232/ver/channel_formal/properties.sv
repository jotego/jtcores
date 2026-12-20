bind jt007232_channel jt007232_channel_properties u_properties(.*);

module jt007232_channel_properties(
    input clk, rst, cen_q, loop, play, load, busy, pend, rom_ok, over,
    input [1:0] hold, pre_sel,
    input [11:0] cnt, pre0,
    input [16:0] rom_addr, rom_start,
    input [7:0] rom_dout,
    input signed [6:0] snd
);

reg seen = 0;
reg queued = 0;
reg [16:0] command;
reg held = 0;
wire ready = !hold && rom_ok;

always @(posedge clk) begin
    if (!seen) assume(rst);
    seen <= 1;
    if (rst) begin
        queued <= 0;
        held <= 0;
    end else begin
        held <= play;
        if (play) command <= rom_start;
        if (cen_q) queued <= 0;
        else if (play && !held) queued <= 1;
    end
    if (seen && !rst && !$past(rst)) begin
        assert(queued == pend);
        if ($past(load || (cen_q && over))) assert(cnt == $past(pre0));
        else if (!$past(cen_q)) assert($stable(cnt));
        else if (!$past(pre_sel[1])) assert(cnt == $past(cnt) + 1'd1);
        else begin
            assert(cnt[7:0] == $past(cnt[7:0]) + 1'd1);
            assert(cnt[11:8] == $past(cnt[11:8]) + 1'd1);
        end
        if (!$past(cen_q && ready)) assert($stable(snd));
        else assert(snd == ($past(rom_dout[6:0]) ^ 7'h40));
        if (!$past(cen_q)) assert($stable({busy,rom_addr}));
        else if ($past(play || queued)) begin
            assert(busy && rom_addr == $past(play ? rom_start : command));
        end else if ($past(busy && ready && rom_dout[7])) begin
            assert(busy == $past(loop));
            assert(rom_addr == $past(loop ? rom_start : 17'd0));
        end else begin
            assert($stable(busy));
            if (!$past(busy && over)) assert($stable(rom_addr));
            else if (!$past(pre_sel[1])) assert(rom_addr == $past(rom_addr) + 1'd1);
            else begin
                assert(rom_addr[3:0] == $past(rom_addr[3:0]) + 1'd1);
                assert(rom_addr[7:4] == $past(rom_addr[7:4]) + 1'd1);
                assert(rom_addr[11:8] == $past(rom_addr[11:8]) + 1'd1);
                assert(rom_addr[16:12] == $past(rom_addr[16:12]) + 1'd1);
            end
        end
        cover($past(cen_q && queued && !play && !rom_ok) && busy);
        cover($past(cen_q && busy && ready && rom_dout[7] && loop && !play && !queued));
        cover($past(busy) && !busy);
    end
end

endmodule
