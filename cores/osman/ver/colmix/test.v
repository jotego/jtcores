`timescale 1ns/1ps
module test;
reg clk=0;
always #5 clk=~clk;
reg [7:0] pf1=0, pf2=0;
reg [11:0] obj=0;
reg hv=0;
wire [9:0] addr;
jtosman_colmix dut(.clk(clk),.pxl_cen(1'b1),.LHBL(1'b1),.LVBL(1'b1),
    .pf1_pxl(pf1),.pf2_pxl(pf2),
    .obj_pxl(obj),.pal_addr(addr),.pal_data(16'd0),.palhi_data(16'd0),
    .pal888(hv),.wc(1'b0),.red(),.green(),.blue());
integer mode, pri, opacity, count=0;
reg [9:0] expected;
initial begin
    // Compose pixels in the respective MAME back-to-front draw order.
    for(mode=0;mode<2;mode=mode+1)
    for(pri=0;pri<4;pri=pri+1)
    for(opacity=0;opacity<8;opacity=opacity+1) begin
        @(negedge clk);
        hv=mode;
        pf1=8'ha0 | (opacity[0] ? 8'h5 : 8'h0);
        pf2=8'hb0 | (opacity[1] ? 8'h6 : 8'h0);
        obj={1'b0,pri[1:0],5'h12,opacity[2] ? 4'h7 : 4'h0};
        if(mode==1) begin
            expected={2'b01,pf2}; // Heavy Smash PF2 TILEMAP_DRAW_OPAQUE
            if(opacity[2]) expected=10'h327;
            if(opacity[0]) expected={2'b00,pf1};
        end else begin
            expected=10'h100; // simpl156 fills palette pen 256
            if(opacity[2] && pri>=2) expected=10'h327;
            if(opacity[1]) expected={2'b01,pf2};
            if(opacity[2] && pri==1) expected=10'h327;
            if(opacity[0]) expected={2'b00,pf1};
            if(opacity[2] && pri==0) expected=10'h327;
        end
        @(posedge clk); #1;
        if(addr!==expected) $fatal(1,"mode=%0d pri=%0d opacity=%0d expected=%h got=%h",mode,pri,opacity,expected,addr);
        count=count+1;
    end
    $display("PASS: %0d MAME draw-order combinations (Heavy Smash and simpl156)",count);
    $finish;
end
endmodule
