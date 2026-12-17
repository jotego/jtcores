// SPDX-License-Identifier: GPL-3.0-or-later
// Generate 416 active pixels on a 512-clock line. Emulate the renderer
// writing an address pattern and verify the preceding page during scanout.
`timescale 1ns/1ps
module lf_tb;
reg clk=0, rst=1;
always #5.207 clk=~clk;
integer n=0, row=0, frames=0;
reg [8:0] game_hdump=0;
wire [7:0] game_vrender=row+1;
wire hs=game_hdump<32, vs=row>=250 && row<253;
wire LHBL=game_hdump>=64 && game_hdump<480;
// The CCU changes vertical blank during horizontal blank, before HLD.
wire [8:0] video_row = row + (game_hdump >= 482);
wire LVBL=video_row>=23 && video_row<247;
wire pxl_cen=n==11;
always @(posedge clk) if (!rst) begin
    n <= pxl_cen ? 0 : n+1;
    if (pxl_cen) begin
        game_hdump <= game_hdump+1'd1;
        if (&game_hdump) begin
            if (row==263) begin
                frames <= frames+1;
                row <= 0;
            end else row <= row+1;
        end
    end
end
reg [8:0] ln_addr=0;
reg [15:0] ln_data=0;
reg ln_we=0,ln_done=0;
wire ln_vs,ln_lvbl,ln_hs,sram_ceN,sram_oeN,sram_weN,sram_dataDir;
wire [7:0] ln_v;
wire [15:0] ln_pxl,ln_dout,sram_dataOut;
wire [1:0] sram_writeMaskN;
wire [17:0] sram_address;
reg [15:0] sram[0:262143];
wire [15:0] #12 sram_dataIn = !sram_oeN ? sram[sram_address] : 16'hzzzz;
jtframe_gamebub_lf dut(.*);
integer writes=0, reads=0;
reg page;
function automatic [15:0] pattern(input [17:0] addr);
    pattern = addr[15:0] ^ {addr[17:16], 14'd0};
endfunction
always @(posedge sram_weN) if(!rst && !sram_ceN) begin
    if(!sram_oeN || !sram_dataDir || |sram_writeMaskN) $fatal(1,"SRAM direction");
    if (sram_dataOut !== pattern(sram_address))
        $fatal(1,"SRAM write %h data %h",sram_address,sram_dataOut);
    sram[sram_address]=sram_dataOut;
    writes=writes+1;
end
initial forever begin
    @(posedge ln_hs);
    @(negedge clk);
    ln_done=0;
    for(integer x=0;x<512;x=x+1) begin
        ln_addr=x; ln_data=pattern({dut.frame,ln_v,x[8:0]}); ln_we=1;
        repeat(3) @(negedge clk);
    end
    ln_we=0;
    ln_done=1;
end
always @(posedge clk) if(frames==4 && pxl_cen && LHBL && LVBL) begin
    page = ~dut.frame;
    #1;
    if (ln_pxl !== pattern({page,row[7:0],game_hdump-9'd1}))
        $fatal(1,"Frame read y=%d x=%d saw %h writes=%d",row,game_hdump-1,ln_pxl,writes);
    reads=reads+1;
end
initial begin
    repeat(20) @(negedge clk); rst=0;
    wait(frames==5);
    if (reads!=416*224) $fatal(1,"Incomplete frame");
    $display("PASS Game Bub SRAM %d writes, %d active pixels",writes,reads);
    $finish;
end
initial #100000000 $fatal(1,"timeout");
endmodule
