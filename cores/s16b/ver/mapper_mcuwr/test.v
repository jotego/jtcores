`timescale 1ns / 1ps

module test;

`include "test_tasks.vh"

reg         rst=1, clk=0;
reg  [23:1] addr=0;
reg  [15:0] cpu_dout=0;
reg  [ 1:0] cpu_dsn=3;
reg         cpu_asn=1, cpu_rnw=1;
reg  [ 7:0] mcu_dout=0;
reg  [15:0] mcu_addr=0;
reg         mcu_acc=0, mcu_wr=0;
wire        cpu_cen, cpu_cenb, cpu_rst, none;

always #10.417 clk = ~clk;

task cpu_write(input [23:0] a, input [15:0] d);
begin
    @(posedge clk);
    addr     = a[23:1];
    cpu_dout = d;
    cpu_rnw  = 0;
    cpu_asn  = 0;
    cpu_dsn  = 0;
    repeat(4) @(posedge clk);
    cpu_asn  = 1;
    cpu_dsn  = 3;
    cpu_rnw  = 1;
    repeat(2) @(posedge clk);
end
endtask

initial begin
    repeat(8) @(posedge clk);
    rst = 0;
    repeat(8) @(posedge clk);
    // the CPU maps region 3 (work RAM) to $FF0000
    cpu_write(24'h3c002e, 16'h00ff);
    assert_msg(uut.mmr[23]==8'hff, "CPU write to the mapper failed");
    // first MCU write while the CPU writes to work RAM
    @(posedge clk);
    addr     = 24'hffff3e >> 1;
    cpu_dout = 16'h000f;
    cpu_rnw  = 0;
    cpu_asn  = 0;
    cpu_dsn  = 0;
    mcu_addr = 16'hff07;
    mcu_dout = 8'h55;
    mcu_acc  = 1;
    mcu_wr   = 1;
    repeat(4) @(posedge clk);
    mcu_acc  = 0;
    mcu_wr   = 0;
    cpu_asn  = 1;
    cpu_dsn  = 3;
    cpu_rnw  = 1;
    repeat(4) @(posedge clk);
    assert_msg(uut.cpu_sel==0, "The MCU did not take the mapper");
    assert_msg(uut.mmr[7]==8'h55, "The MCU write was lost");
    assert_msg(uut.mmr[31]==8'h00, "The CPU data was written to the mapper");
    assert_msg(uut.mmr[23]==8'hff, "The RAM region changed");
    pass();
end

jts16b_mapper uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    ( 1'b0      ),
    .cpu_cen    ( cpu_cen   ),
    .cpu_cenb   ( cpu_cenb  ),
    .cpu_rst    ( cpu_rst   ),
    .bus_cs     ( 1'b0      ),
    .bus_busy   ( 1'b0      ),
    .bus_legit  ( 1'b0      ),
    .vint       ( 1'b0      ),
    .addr       ( addr      ),
    .cpu_dout   ( cpu_dout  ),
    .cpu_dsn    ( cpu_dsn   ),
    .bus_dsn    (           ),
    .bus_asn    (           ),
    .cpu_ipln   (           ),
    .cpu_haltn  (           ),
    .cpu_vpan   (           ),
    .mapper_dout(           ),
    .none       ( none      ),
    .cpu_berrn  (           ),
    .cpu_brn    (           ),
    .cpu_bgn    ( 1'b1      ),
    .cpu_bgackn (           ),
    .cpu_dtackn (           ),
    .cpu_asn    ( cpu_asn   ),
    .cpu_fc     ( 3'd5      ),
    .cpu_rnw    ( cpu_rnw   ),
    .bus_rnw    (           ),
    .sndmap_rd  ( 1'b0      ),
    .sndmap_wr  ( 1'b0      ),
    .sndmap_din ( 8'd0      ),
    .sndmap_dout(           ),
    .sndmap_pbf (           ),
    .mcu_en     ( 1'b1      ),
    .mcu_dout   ( mcu_dout  ),
    .mcu_din    (           ),
    .mcu_addr   ( mcu_addr  ),
    .mcu_acc    ( mcu_acc   ),
    .mcu_wr     ( mcu_wr    ),
    .mcu_intn   (           ),
    .addr_out   (           ),
    .bus_dout   ( 16'd0     ),
    .bus_din    (           ),
    .active     (           ),
    .debug_bus  ( 8'd0      ),
    .st_addr    ( 8'd0      ),
    .st_dout    (           )
);

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

endmodule
