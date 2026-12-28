bind jtframe_pole jtframe_pole_properties #(.WS(WS),.WA(WA),.HIGHPASS(HIGHPASS)) u_properties(.*);

module jtframe_pole_properties #(parameter WS=16, WA=8, HIGHPASS=0)(
    input                            rst, clk, sample,
    input signed          [WS-1:0]   sin, sin_l, factor,
    input                 [WA-1:0]   a, fraction,
    input signed            [WS:0]   full_out, fmux,
    input signed        [2*WS-1:0]   last_prod, prod,
    input signed [WS+HIGHPASS-1:0]   sout
);

localparam SW=WS+WA+1;

reg seen=0, sampled=0;
reg [WA-1:0] last_a=0;
reg signed [WS  :0] last_full=0, last_target=0;
reg signed [SW-1:0] last_state=0;
reg signed [2*WS-1:0] expected=0;

wire signed   [WS:0] target = sin+sin_l;
wire signed [SW-1:0] state  = $signed({full_out,fraction});

always @(posedge clk) begin
    if( !seen ) assume(rst);
    if( seen && sample ) assume(!sampled && a==last_a);
    seen        <= 1;
    sampled     <= sample && !rst;
    last_a      <= a;
    last_full   <= full_out;
    last_target <= target;
    last_state  <= state;
    expected    <= prod + (sample ? last_prod : $signed({1'b0,fraction}));
    if( a!=0 || !sample )
        assert(factor==(sample ? (1<<<WA)-$signed({1'b0,a}) : $signed({1'b0,a})));
    assert(fmux==(sample ? target : full_out));
    assert(prod==factor*fmux);
    if( HIGHPASS ) assert(sout == sin_l-(full_out>>>1));
    else           assert(sout == full_out>>>1);
    if( seen ) begin
        if( $past(rst) ) begin
            assert(state==0 && last_prod==0 && sin_l==0 && !sampled);
        end else if( !sampled ) begin
            assert($stable({full_out,fraction,sin_l}));
            assert(last_prod==expected);
        end else begin
            assert(sin_l==$past(sin));
            if( last_a==0 ) begin
                assert(full_out=={sin_l,1'b0} && fraction==0);
            end else begin
                assert(state==expected[SW-1:0]);
`ifdef CONVERGENCE
                assert(state==expected);
                if( last_target==last_full ) assert(state==last_state);
                if( last_target> last_full ) assert(state>last_state && full_out<=last_target);
                if( last_target< last_full ) assert(state<last_state && full_out>=last_target);
`endif
            end
        end
`ifdef CONVERGENCE
        if( !sampled ) assert(last_prod==$signed({1'b0,last_a})*full_out+$signed({1'b0,fraction}));
`endif
        cover(sampled && last_a!=0 && last_full<last_target && full_out==last_target && last_target<0);
        cover(sampled && last_a!=0 && last_full>last_target && full_out==last_target && last_target>0);
        cover(sampled && last_a!=0 && last_full+1==last_target && full_out==last_full);
        cover(sampled && last_a!=0 && last_full-1==last_target && full_out==last_full);
        cover(sampled && last_a==0 && full_out!=0);
        cover(sampled && last_a!=0 && last_full==last_target && fraction!=0);
    end
end

endmodule
