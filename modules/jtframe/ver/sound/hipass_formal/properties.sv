bind jtframe_hipass jtframe_hipass_properties #(.WS(WS),.WA(WA)) u_properties(.*);

module jtframe_hipass_properties #(parameter WS=16, WA=8)(
    input                         rst, clk, sample,
    input signed       [WS-1:0]   sin, sin_l, sout, factor, fmux, delta,
    input              [WA-1:0]   a, b, fraction,
    input signed     [2*WS-1:0]   prod,
    input signed    [WS+WA-1:0]   last_prod,
    input signed    [WS+WA  :0]   sum
);

localparam SW=WS+WA+1;
localparam signed [WS+1:0] MAX=(1<<<(WS-1))-1, MIN=-(1<<<(WS-1));

reg seen=0, sampled=0, last_still=0;
reg [WA-1:0] last_a=0;
reg signed [WS-1:0] last_out=0;
reg signed [SW-1:0] last_state=0, expected=0;

wire signed   [WS:0] step   = sin-sin_l;
wire signed   [WS:0] whole  = expected>>>WA;
wire signed [SW-1:0] state  = $signed({sout,fraction});

always @(posedge clk) begin
    if( !seen ) assume(rst);
    if( seen && sample ) assume(!sampled && a==last_a);
    seen       <= 1;
    sampled    <= sample && !rst;
    last_a     <= a;
    last_out   <= sout;
    last_still <= sin==sin_l;
    last_state <= state;
    expected   <= sample ? sum : $signed(prod[WS+WA-1:0]) + $signed({1'b0,fraction});
    assert(delta==(step>MAX ? MAX : step<MIN ? MIN : step));
    assert(factor==(sample ? $signed({1'b0,b}) : $signed({1'b0,a})));
    assert(fmux==(sample ? delta : sout));
    assert(prod==factor*fmux);
    assert(sum==$signed(prod[WS+WA-1:0])+last_prod);
`ifdef CONVERGENCE
    assert(prod==$signed(prod[WS+WA-1:0]));
`endif
    if( seen ) begin
        if( $past(rst) ) begin
            assert(state==0 && last_prod==0 && sin_l==0 && !sampled);
        end else if( !sampled ) begin
            assert($stable({sout,fraction,sin_l}));
            assert(last_prod==$signed(expected[WS+WA-1:0]));
`ifdef CONVERGENCE
            assert(last_prod==expected);
`endif
        end else begin
            assert(sin_l==$past(sin));
            assert(fraction==expected[WA-1:0]);
            assert(sout==(whole>MAX ? MAX : whole<MIN ? MIN : whole));
`ifdef CONVERGENCE
            if( last_still ) begin
                assert(state==expected);
                if( last_out==0 ) assert(state==last_state);
                if( last_out> 0 ) assert(state<last_state && sout>=0);
                if( last_out< 0 ) assert(state>last_state && sout<=0);
            end
`endif
        end
`ifdef CONVERGENCE
        if( !sampled ) assert(last_prod==$signed({1'b0,last_a})*sout+$signed({1'b0,fraction}));
`endif
        cover(sampled && last_still && last_out>0 && sout==0);
        cover(sampled && last_still && last_out<0 && sout==0);
        cover(sampled && last_still && last_out==-1 && sout==-1);
        cover(sampled && last_still && last_out==0 && fraction!=0);
        cover(sampled && whole>MAX);
        cover(sampled && whole<MIN);
    end
end

endmodule
