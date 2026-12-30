`timescale 1ns/1ps

module test;

reg clk = 1'b0;
always #5 clk = ~clk;

reg       rst = 1'b1;
reg       rdclk = 1'b1;
reg       vfind = 1'b1;
reg       ild2 = 1'b1;
reg       v1b = 1'b0;
reg       h2 = 1'b0;
reg [4:0] h = 5'd8;

wire       over48;
wire [5:0] even_addr, odd_addr;
wire [5:0] build_addr = v1b ? odd_addr : even_addr;
wire [5:0] display_addr = v1b ? even_addr : odd_addr;

sg0140_sort48 dut (
    .clk     ( clk       ),
    .rst     ( rst       ),
    .RDCLK   ( rdclk     ),
    .VFIND   ( vfind     ),
    .XSDTS   ( 1'b1      ),
    .ILD2    ( ild2      ),
    .V1B     ( v1b       ),
    .NH2     ( ~h2       ),
    .H2      ( h2        ),
    .H2_2    ( h2        ),
    .H       ( h         ),
    .OVER48  ( over48    ),
    .DMA2_EA ( even_addr ),
    .DMA2_OA ( odd_addr  )
);

task tick;
    begin
        @(posedge clk);
        #1;
    end
endtask

task check_build;
    input [5:0] expected_addr;
    input       expected_full;
    begin
        if (build_addr !== expected_addr || over48 !== expected_full)
            $fatal(1, "FAIL V1B=%0b: build=%0d full=%0b, expected %0d/%0b",
                   v1b, build_addr, over48, expected_addr, expected_full);
    end
endtask

task check_display;
    input [4:0] bucket;
    input       lane;
    input [5:0] expected_addr;
    begin
        @(negedge clk);
        h = bucket;
        h2 = lane;
        #1;
        if (display_addr !== expected_addr)
            $fatal(1, "FAIL V1B=%0b H=%0d H2=%0b: display=%0d, expected %0d",
                   v1b, h, h2, display_addr, expected_addr);
    end
endtask

task start_epoch;
    input bank;
    begin
        @(negedge clk);
        v1b = bank;
        ild2 = 1'b0;
        tick();
        @(negedge clk);
        ild2 = 1'b1;
        tick();
        check_build(6'd16, 1'b0);
    end
endtask

task transfer;
    input [5:0] addr_before, addr_after;
    input       full_before, full_after;
    begin
        @(negedge clk);
        vfind = 1'b0;
        rdclk = 1'b0;
        tick();
        check_build(addr_before, full_before);
        tick();
        check_build(addr_before, full_before);
        @(negedge clk);
        rdclk = 1'b1;
        tick();
        check_build(addr_after, full_after);
    end
endtask

task fill_bank;
    integer entry;
    reg [5:0] addr;
    begin
        for (entry = 0; entry < 48; entry = entry + 1) begin
            addr = 6'd16 + entry[5:0];
            transfer(addr, addr + 6'd1, 1'b0, entry == 47);
        end
        // The bus wraps after slot 63, but OVER48 prohibits address 0.
        transfer(6'd0, 6'd0, 1'b1, 1'b1);
    end
endtask

task check_permutation;
    integer entry;
    begin
        for (entry = 0; entry < 24; entry = entry + 1) begin
            check_display(5'd8 + entry[4:0], 1'b1, 6'd16 + entry[5:0]);
            check_display(5'd8 + entry[4:0], 1'b0, 6'd40 + entry[5:0]);
        end
    end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0, test);

    repeat (3) tick();
    @(negedge clk);
    rst = 1'b0;
    start_epoch(1'b0);
    check_permutation();
    fill_bank();

    // At OVER48 the pending VFIND level can carry into the next line, but
    // cannot retire a nonexistent entry before VFIND first releases high.
    start_epoch(1'b1);
    transfer(6'd16, 6'd16, 1'b0, 1'b0);
    @(negedge clk);
    vfind = 1'b1;
    tick();
    check_permutation();
    fill_bank();

    $display("PASS: SORT48 physical read permutation and 48-transfer limit on both banks");
    $finish;
end

endmodule
