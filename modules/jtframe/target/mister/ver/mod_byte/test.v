`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

`ifdef JTFRAME_CRT480I
localparam MW=19;
`else
localparam MW=18;
`endif

reg           clk=0, rst=1, hps_download=0, hps_wr=0;
reg    [26:0] hps_addr=0;
reg    [ 7:0] hps_dout=0;
wire [MW-1:0] core_mod;
wire   [ 7:0] game_vol;

always #5 clk=~clk;

task mod_write(input [1:0] addr, input [7:0] data);
begin
    @(negedge clk);
    hps_addr = {25'd0, addr};
    hps_dout = data;
    hps_wr   = 1;
    @(negedge clk);
    hps_wr   = 0;
    repeat (2) @(negedge clk);
end
endtask

initial begin
    repeat (4) @(negedge clk);
    rst=0;
    hps_download=1;
    mod_write(0, 8'h82);
    mod_write(1, 8'h80);
    hps_download=0;
    repeat (4) @(negedge clk);
    assert_msg(core_mod[7:0]==8'h82,"mod byte 0 keeps bit 7");
    assert_msg(core_mod[MW-1:8]==0,"upper core_mod bits stay clear");
    assert_msg(game_vol==8'h80,"byte 1 is the game volume");
    hps_download=1;
    mod_write(0, 8'h03);
    mod_write(1, 8'h40);
    mod_write(2, 8'h07);
    hps_download=0;
    repeat (4) @(negedge clk);
    assert_msg(core_mod[7:0]==8'h03,"bit 7 clears with the next MRA");
`ifdef JTFRAME_CRT480I
    assert_msg(core_mod[18:16]==3'b111,"byte 2 sets bits 18:16");
`else
    assert_msg(core_mod[17:16]==2'b11,"byte 2 sets bits 17:16");
`endif
    pass();
end

jtframe_mister_dwnld uut(
    .rst            ( rst           ),
    .clk            ( clk           ),
    .dwnld_busy     ( 1'b0          ),
    .prog_we        ( 1'b0          ),
    .prog_rdy       ( 1'b0          ),
    .hps_download   ( hps_download  ),
    .hps_upload     ( 1'b0          ),
    .hps_index      ( 8'd1          ),
    .hps_wr         ( hps_wr        ),
    .hps_addr       ( hps_addr      ),
    .hps_dout       ( hps_dout      ),
    .hps_wait       (               ),
    .ioctl_rom      (               ),
    .ioctl_wr       (               ),
    .ioctl_ram      (               ),
    .ioctl_cart     (               ),
    .ioctl_cheat    (               ),
    .ioctl_lock     (               ),
    .ioctl_addr     (               ),
    .ioctl_dout     (               ),
    .core_mod       ( core_mod      ),
`ifdef JTFRAME_CRT480I
    .core_mod_ok    (               ),
`endif
    .game_vol       ( game_vol      ),
    .status         ( 32'd0         ),
    .dipsw          (               ),
    .cheat          (               ),
    .ddram_busy     ( 1'b0          ),
    .ddram_burstcnt (               ),
    .ddram_addr     (               ),
    .ddram_dout     ( 64'd0         ),
    .ddram_dout_ready( 1'b0         ),
    .ddram_rd       (               )
);

endmodule
