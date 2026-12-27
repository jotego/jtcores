`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg         clk=0, rst=1, rd=0, wr=0, clr=0;
reg  [ 1:0] div=0;
reg  [ 7:0] din, rom_data;
wire [ 7:0] dout;
wire [10:0] rom_addr;
wire        irqn, stn, cen;

assign cen = div==0;

always #5 clk=~clk;
always @(posedge clk) div<=div+1'd1;

always @(posedge clk) begin
    case(rom_addr)
        11'h7fe: rom_data <= 8'h00;
        11'h7ff: rom_data <= 8'h80;
        11'h080: rom_data <= 8'ha6;
        11'h081: rom_data <= 8'hff;
        11'h082: rom_data <= 8'hb7;
        11'h083: rom_data <= 8'h01;
        11'h084: rom_data <= 8'hb7;
        11'h085: rom_data <= 8'h05;
        11'h086: rom_data <= 8'h01;
        11'h087: rom_data <= 8'h02;
        11'h088: rom_data <= 8'hfd;
        11'h089: rom_data <= 8'h13;
        11'h08a: rom_data <= 8'h01;
        11'h08b: rom_data <= 8'hb6;
        11'h08c: rom_data <= 8'h00;
        11'h08d: rom_data <= 8'h12;
        11'h08e: rom_data <= 8'h01;
        11'h08f: rom_data <= 8'hb7;
        11'h090: rom_data <= 8'h00;
        11'h091: rom_data <= 8'ha6;
        11'h092: rom_data <= 8'hff;
        11'h093: rom_data <= 8'hb7;
        11'h094: rom_data <= 8'h04;
        11'h095: rom_data <= 8'h15;
        11'h096: rom_data <= 8'h01;
        11'h097: rom_data <= 8'h14;
        11'h098: rom_data <= 8'h01;
        11'h099: rom_data <= 8'h3f;
        11'h09a: rom_data <= 8'h04;
        11'h09b: rom_data <= 8'h20;
        11'h09c: rom_data <= 8'he9;
        default: rom_data <= 8'hff;
    endcase
end

jtkunio_mcu uut(
    .rst        ( rst      ),
    .clk        ( clk      ),
    .cen        ( cen      ),
    .rd         ( rd       ),
    .wr         ( wr       ),
    .clr        ( clr      ),
    .cpu_dout   ( din      ),
    .dout       ( dout     ),
    .stn        ( stn      ),
    .irqn       ( irqn     ),
    .rom_addr   ( rom_addr ),
    .rom_data   ( rom_data )
);

task send(input [7:0] value);
    din = value;
    wr = 1;
    repeat(4) @(negedge clk);
    wr = 0;
    assert_msg(irqn===0,"Request missing");
endtask

task receive(input [7:0] value);
    wait(stn===0);
    @(negedge clk);
    assert_msg(dout===value,"MCU echoed the wrong byte");
    rd = 1;
    @(negedge clk);
    rd = 0;
    assert_msg(stn===1,"Read failed to clear reply");
endtask

initial begin
    repeat(16) @(negedge clk);
    rst = 0;
    repeat(512) @(negedge clk);
    send(8'ha5);
    @(negedge uut.pb_out[1]);
    while(!uut.pb_out[1]) begin
        @(negedge clk);
        assert_msg(irqn===0,"Request cleared before PB1 rose");
    end
    @(negedge clk);
    assert_msg(irqn===1,"PB1 rising edge did not acknowledge the request");
    send(8'h5a);
    receive(8'ha5);
    receive(8'h5a);
    assert_msg(irqn===1,"Second request still pending");
    send(8'hff);
    clr = 1;
    @(negedge clk);
    assert_msg({irqn,stn}===2'b11,"Clear failed");
    pass();
end

initial begin
    repeat(5000) @(negedge clk);
    fail();
end

endmodule
