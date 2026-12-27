bind jt053260_channel jt053260_channel_properties u_properties(.*);

module jt053260_channel_properties(
    input clk, rst, cen, swap, keyon, loop, adpcm_en, adpcm_cnt, bsy, keyon_l,
    input [7:0] rom_data,
    input [3:0] nibble,
    input [15:0] cnt, length,
    input [20:0] start, rom_addr,
    input [11:0] pitch_cnt, pitch,
    input signed [7:0] pre_snd, kadpcm,
    input signed [15:0] snd_l, snd_r
);

reg seen = 0;
wire step = cen && keyon && bsy && &pitch_cnt;
wire advance = step && (!adpcm_en || !adpcm_cnt);
wire signed [9:0] sum = $signed(pre_snd) + $signed(kadpcm);
wire signed [7:0] limited = sum > 127 ? 8'sh7f : sum < -128 ? 8'sh80 : sum[7:0];

always @(posedge clk) begin
    if (!seen) assume(rst);
    seen <= 1;
    if (nibble == 0) assert(kadpcm == 0);
    else if (nibble < 8) assert(kadpcm == (8'd1 << (nibble-1)));
    else assert(kadpcm == -(8'sd1 <<< (15-nibble)));
    assert(nibble == ((swap == adpcm_cnt) ? rom_data[3:0] : rom_data[7:4]));
    if (seen) begin
        assert(!bsy || keyon_l);
        assert(rom_addr == $past(swap ? start - cnt : start + cnt));
        if ($past(rst)) begin
            assert(!bsy && !cnt && !pre_snd);
            assert(snd_l == 0 && snd_r == 0);
        end else if (!$past(cen)) begin
            assert($stable({cnt,bsy,pitch_cnt,adpcm_cnt,pre_snd}));
        end else if (!$past(keyon)) assert(!bsy && !pre_snd);
        else if (!$past(keyon_l)) begin
            assert(bsy && !cnt && adpcm_cnt && pitch_cnt == $past(pitch));
        end else if ($past(bsy)) begin
            if ($past(step)) begin
                assert(adpcm_cnt != $past(adpcm_cnt));
                assert(pre_snd == $past(adpcm_en ? limited : rom_data));
            end else assert($stable({pre_snd,adpcm_cnt}));
            if ($past(advance && cnt == length && loop)) assert(!cnt && bsy);
            else begin
                assert(cnt == $past(cnt) + $past(advance));
                assert(bsy == !$past(advance && cnt == length));
            end
        end
        cover(!rst && step && adpcm_en && sum > 127);
        cover(!rst && step && adpcm_en && sum < -128);
        cover(!rst && advance && loop && cnt == length && swap);
        cover(!rst && !bsy && $past(bsy && keyon && !rst));
    end
end

endmodule
