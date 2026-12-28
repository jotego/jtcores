bind jtx1010_acc jtx1010_acc_properties u_properties(.*);

module jtx1010_acc_properties(
    input clk, cen, sample,
    input [3:0] ch,
    input [4:0] st,
    input [7:0] cfg,
    input signed [15:0] pcm_l, pcm_r, wav_l, wav_r, acc_l, acc_r, snd_l, snd_r
);

reg seen = 0;
wire signed [15:0] left = cfg[1] ? wav_l : pcm_l;
wire signed [15:0] right = cfg[1] ? wav_r : pcm_r;
wire add = cen && st == 31;

always @(posedge clk) begin
    seen <= 1;
    if (seen) begin
        if ($past(cen)) assert(sample == $past(add));
        else assert($stable(sample));
        if ($past(add && ch == 0)) begin
            assert({snd_l,snd_r} == $past({acc_l,acc_r}));
            assert({acc_l,acc_r} == $past({left,right}));
        end else begin
            assert($stable({snd_l,snd_r}));
            if ($past(add)) begin
                assert(acc_l == $past(acc_l + left));
                assert(acc_r == $past(acc_r + right));
            end else assert($stable({acc_l,acc_r}));
        end
        cover($past(add && cfg[1] && ch == 0 && left != pcm_l));
        cover($past(add && !cfg[1] && ch == 15 && right != wav_r));
    end
end

endmodule
