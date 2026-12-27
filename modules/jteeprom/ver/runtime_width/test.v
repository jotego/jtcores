`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

reg         clk=0, rst=1;
reg         scs=0, sclk=0, sdi=0, short_cmd=1;
reg         dump_we=0;
reg  [11:0] dump_addr=0;
reg  [ 7:0] dump_din=0;
wire [ 7:0] dump_dout;
wire        sdo;

always #5 clk=~clk;

jt9346_16b8b_configurable #(.AW(10),.CW_SHORT(6),.DW(16)) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .sclk       ( sclk      ),
    .sdi        ( sdi       ),
    .sdo        ( sdo       ),
    .scs        ( scs       ),
    .short_cmd  ( short_cmd ),
    .dump_clk   ( clk       ),
    .dump_addr  ( dump_addr ),
    .dump_we    ( dump_we   ),
    .dump_din   ( dump_din  ),
    .dump_dout  ( dump_dout ),
    .dump_clr   ( 1'b0      ),
    .dump_flag  (           )
);

task byte_write(input [11:0] address, input [7:0] data);
    @(negedge clk);
    dump_we=1;
    dump_addr=address;
    dump_din=data;
endtask

task word_write(input [11:0] address, input [15:0] data);
    byte_write(address,     data[7:0]);
    byte_write(address+1'b1,data[15:8]);
endtask

task check_word(input [11:0] address, input [15:0] expected);
    reg [15:0] actual;
    @(negedge clk);
    dump_we=0;
    dump_addr=address;
    repeat (2) @(negedge clk);
    actual[7:0]=dump_dout;
    dump_addr=address+1'b1;
    repeat (2) @(negedge clk);
    actual[15:8]=dump_dout;
    assert_msg(actual===expected, $sformatf("dump byte address %h gives %h, want %h",address,actual,expected));
endtask

task bit_transfer(input bit value);
    @(negedge clk);
    sdi=value;
    repeat (2) @(negedge clk);
    sclk=1;
    repeat (2) @(negedge clk);
    sclk=0;
endtask

task bits_write(input integer count, input [15:0] data);
    integer i;
    for(i=count-1;i>=0;i=i-1) bit_transfer(data[i]);
endtask

task start_command;
    @(negedge clk);
    scs=1;
    bit_transfer(0);
    bit_transfer(1);
endtask

task address_command(input [1:0] op,input integer width,input [9:0] address);
    bits_write(2,{14'd0,op});
    bits_write(width,{6'd0,address});
endtask

task finish_command;
    repeat (3) @(negedge clk);
    scs=0;
    repeat (3) @(negedge clk);
endtask

task check_read_data(input [15:0] expected);
    integer i;
    reg [15:0] actual;
    assert_msg(sdo===1'b0, "serial read dummy zero");
    for(i=15;i>=0;i=i-1) begin
        bit_transfer(0);
        actual[i]=sdo;
    end
    assert_msg(actual===expected, $sformatf("serial read gives %h, want %h",actual,expected));
    finish_command();
endtask

task check_serial_word(input integer width,input [9:0] address,input [15:0] expected);
    start_command();
    address_command(2'b10,width,address);
    check_read_data(expected);
endtask

task serial_write(input integer width,input [9:0] address,input [15:0] data);
    start_command();
    address_command(2'b01,width,address);
    bits_write(16,data);
    finish_command();
endtask

task bulk(input integer width,input [9:0] address,input [15:0] data,input bit writes_data);
    start_command();
    address_command(2'b00,width,address);
    if(writes_data) bits_write(16,data);
    if(writes_data || {address[width-1],address[width-2]}==2'b10) begin
        // End the command immediately. CS can then be raised to poll ready.
        scs=0;
        repeat (3) @(negedge clk);
        scs=1;
        repeat (3) @(negedge clk);
        assert_msg(sdo===1'b0, "bulk operation remains busy after CS fall");
        wait(sdo===1'b1);
    end
    finish_command();
endtask

integer word;
initial begin
    repeat(4) @(negedge clk);
    // The host can load every byte before a ROM selects the serial width.
    // Present an invalid address immediately after the final valid byte.
    word_write(12'h000,16'h1234);
    word_write(12'h07e,16'h5678);
    word_write(12'h080,16'h89ab);
    word_write(12'h7fe,16'hcdef);
    word_write(12'h800,16'hfeed);
    check_word(12'h000,16'h1234);
    check_word(12'h7fe,16'hcdef);
    check_word(12'h800,16'hffff);

    rst=0;
    check_serial_word(6,10'h000,16'h1234);
    check_serial_word(6,10'h03f,16'h5678);
    // Changing the mode after the start bit cannot change this transaction.
    start_command();
    short_cmd=0;
    address_command(2'b10,6,10'h03f);
    check_read_data(16'h5678);
    check_serial_word(10,10'h040,16'h89ab);
    check_serial_word(10,10'h3ff,16'hcdef);

    short_cmd=1;
    serial_write(6,10'h03f,16'h1111);
    check_word(12'h07e,16'h1111);
    check_word(12'h080,16'h89ab);
    bulk(6,10'h030,16'h0000,0); // EWEN
    bulk(6,10'h010,16'h3579,1); // WRAL
    for(word=0;word<64;word=word+1) check_word(12'(word<<1),16'h3579);
    check_word(12'h080,16'h89ab);
    check_word(12'h7fe,16'hcdef);
    bulk(6,10'h020,16'h0000,0); // ERAL
    for(word=0;word<64;word=word+1) check_word(12'(word<<1),16'hffff);
    check_word(12'h080,16'h89ab);
    check_word(12'h7fe,16'hcdef);

    // Reinitializing the serial interface does not clear backing storage.
    rst=1;
    short_cmd=0;
    repeat(4) @(negedge clk);
    rst=0;
    check_serial_word(10,10'h03f,16'hffff);
    check_serial_word(10,10'h040,16'h89ab);
    serial_write(10,10'h3ff,16'h123c);
    check_serial_word(10,10'h3ff,16'h123c);
    bulk(10,10'h300,16'h0000,0); // EWEN
    bulk(10,10'h100,16'he13a,1); // WRAL
    check_word(12'h000,16'he13a);
    check_word(12'h080,16'he13a);
    check_word(12'h7fe,16'he13a);
    bulk(10,10'h200,16'h0000,0); // ERAL
    check_word(12'h000,16'hffff);
    check_word(12'h080,16'hffff);
    check_word(12'h7fe,16'hffff);
    pass();
end

initial begin
    #100000;
    fail("timeout");
end

endmodule
