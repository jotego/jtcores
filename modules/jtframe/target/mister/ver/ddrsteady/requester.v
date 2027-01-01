module requester(
    input             rst, clk,
    output reg [ 7:0] burstcnt,
    output reg [28:0] addr,
    output reg        rd, we,
    output reg [ 7:0] be,
    output reg [63:0] din,
    input             busy,
    input      [63:0] dout,
    input             ready,
    output reg        bad,
    output reg [15:0] reads
);

reg [31:0] lfsr;
reg [63:0] ref_mem[0:16383];
reg [ 7:0] left;
reg [ 5:0] gap;
reg [13:0] ra;
reg        waiting;
integer    k;

initial begin
    rd = 0;
    we = 0;
    for( k=0; k<16384; k=k+1 ) ref_mem[k] = {50'd0,k[13:0]};
end

always @(posedge clk) begin
    lfsr <= { lfsr[30:0], lfsr[31]^lfsr[21]^lfsr[1]^lfsr[0] };
    if( rst ) begin
        lfsr <= 32'h1234_5678;
        rd<=0; we<=0; burstcnt<=0; addr<=0; be<=0; din<=0; bad<=0; reads<=0; left<=0; gap<=20; waiting<=0; ra<=0;
    end else begin
        if( ready ) begin
            if( !waiting || dout!==ref_mem[ra] ) bad <= 1;
            ra   <= ra+14'd1;
            left <= left-8'd1;
            if( left==1 ) begin
                waiting <= 0;
                reads   <= reads+16'd1;
            end
        end
        if( rd && !busy ) rd <= 0;
        if( we && !busy ) begin
            for( k=0; k<8; k=k+1 ) if( be[k] ) ref_mem[addr[13:0]][k*8+:8] = din[k*8+:8];
            we <= 0;
        end
        if( gap!=0 ) gap <= gap-6'd1;
        else if( !rd && !we && !waiting ) begin
            addr <= { 15'd0, 5'd0, lfsr[8:0] };
            if( lfsr[9] ) begin
                we       <= 1;
                burstcnt <= 1;
                be       <= lfsr[17:10];
                din      <= { lfsr, ~lfsr };
            end else begin
                rd       <= 1;
                burstcnt <= 8'd1<<lfsr[12:10]%6;
                left     <= 8'd1<<lfsr[12:10]%6;
                ra       <= { 5'd0, lfsr[8:0] };
                waiting  <= 1;
            end
            gap <= lfsr[20] ? { 4'd0, lfsr[22:21] } : 6'd0;
        end
    end
end

endmodule
