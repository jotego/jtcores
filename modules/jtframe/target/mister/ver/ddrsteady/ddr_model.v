module ddr_model #(parameter SEED=1)(
    input             clk,
    input      [ 7:0] burstcnt,
    input      [28:0] addr,
    input             rd, we,
    input      [ 7:0] be,
    input      [63:0] din,
    output reg        busy,
    output reg [63:0] dout,
    output reg        ready
);

integer seed=SEED, wleft=0, rleft=0, rwait=0, k;
reg [63:0] mem[0:16383];
reg [13:0] wa, ra;

initial begin
    busy  = 0;
    ready = 0;
    dout  = 0;
    for( k=0; k<16384; k=k+1 ) mem[k] = {50'd0,k[13:0]};
end

always @(posedge clk) begin
    busy  <= $urandom(seed)%100 < 4;
    seed   = seed+7;
    ready <= 0;
    if( rleft!=0 ) begin
        if( rwait!=0 ) rwait = rwait-1;
        else if( $urandom%32!=0 ) begin
            ready <= 1;
            dout  <= mem[ra];
            ra     = ra+1;
            rleft  = rleft-1;
        end
    end
    if( rd && !busy ) begin
        ra    = addr[13:0];
        rleft = burstcnt;
        rwait = 5+$urandom%15;
    end
    if( we && !busy ) begin
        if( wleft==0 ) begin
            wa    = addr[13:0];
            wleft = burstcnt;
        end
        for( k=0; k<8; k=k+1 ) if( be[k] ) mem[wa][k*8+:8] = din[k*8+:8];
        wa    = wa+1;
        wleft = wleft-1;
    end
end

endmodule
