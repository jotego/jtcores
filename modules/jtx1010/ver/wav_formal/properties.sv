bind jtx1010_wav jtx1010_wav_properties u_properties(.*);

module jtx1010_wav_properties(
    input clk, cen, keyoff, we,
    input [3:0] ch,
    input [4:0] st,
    input [7:0] cfg, evstep,
    input [15:0] keyon, pitch,
    input [16:0] wav_cnt, env_cnt, nx_env, nx_wav, muxin
);

reg seen = 0;
wire trigger = cfg[0] && !keyon[ch];

always @(posedge clk) begin
    seen <= 1;
    assert(we == (st == 30 || st == 31));
    if (we) assert(muxin == (!cfg[0] ? 17'd0 : st[0] ? nx_wav : nx_env));
    if (seen) begin
        if (!$past(cen)) assert($stable({wav_cnt,env_cnt,nx_env,nx_wav,keyoff}));
        else begin
            if ($past(st == 10 && trigger)) assert(!wav_cnt && !env_cnt);
            if ($past(st == 20)) assert(nx_env == $past(env_cnt + evstep));
            if ($past(st == 21)) assert(keyoff == $past(cfg[2] && nx_env[16]));
            if ($past(st == 25)) begin
                assert(!keyoff);
                assert(nx_wav == $past(wav_cnt + pitch));
            end
        end
        cover($past(cen && st == 10 && trigger && wav_cnt != 0));
        cover($past(cen && st == 21 && cfg[2]) && keyoff);
    end
end

endmodule
