`timescale 1ns/1ps

// FPGA accommodation contract for sheet-14 U148B plus the common-clock edge
// event used by U142/U143/U144/U145 in OBJDMA.
module test;

reg clk = 1'b0;
always #5 clk = ~clk;

reg rst;
reg pre_n;
reg clr_n;
wire q_literal;
wire qn_literal;
wire q_fpga;
wire qn_fpga;

integer errors;
integer comparisons;

// Literal schematic form: D and clock are inactive; only /PRE and /CLR act.
LS74 literal_u148 (
    .CLK (clk),
    .CEN(1'b0),
    .D   (1'b0),
    .PRE (pre_n),
    .CLR (clr_n),
    .Q   (q_literal),
    .QN  (qn_literal)
);

fpga_async_set_clear #(
    .RESET_Q(1'b0)
) dut (
    .clk  (clk),
    .rst  (rst),
    .PRE_N(pre_n),
    .CLR_N(clr_n),
    .Q    (q_fpga),
    .QN   (qn_fpga)
);

task check;
    input condition;
    input [8*100-1:0] message;
    begin
        if (!condition) begin
            errors = errors + 1;
            $display("FAIL: %0s", message);
        end
    end
endtask

task compare_u148;
    begin
        comparisons = comparisons + 1;
        check(q_fpga === q_literal, "FPGA U148 Q differs from literal LS74");
        check(qn_fpga === qn_literal, "FPGA U148 /Q differs from literal LS74");
        check(qn_fpga === ~q_fpga, "FPGA U148 outputs are not complementary");
    end
endtask

task hold_preset;
    input integer clocks;
    integer i;
    begin
        @(negedge clk);
        pre_n = 1'b0;
        #1 compare_u148();
        for (i = 0; i < clocks; i = i + 1) begin
            @(posedge clk);
            #1 compare_u148();
        end
        @(negedge clk);
        pre_n = 1'b1;
        #1 compare_u148();
    end
endtask

task hold_clear;
    input integer clocks;
    integer i;
    begin
        @(negedge clk);
        clr_n = 1'b0;
        #1 compare_u148();
        for (i = 0; i < clocks; i = i + 1) begin
            @(posedge clk);
            #1 compare_u148();
        end
        @(negedge clk);
        clr_n = 1'b1;
        #1 compare_u148();
    end
endtask

// A physical TTL clock edge is represented as a one-cycle event in the common
// 48 MHz domain. Prove that changing D while its source level remains high does
// not cause a second sample. OBJDMA uses this pattern for both VCLK and RDCLK.
reg  source_level;
reg  source_l;
reg  sample_d;
reg  sample_clr_n;
wire source_rise = source_level && !source_l;
wire sampled_q;

always @(posedge clk) begin
    if (rst)
        source_l <= 1'b0;
    else
        source_l <= source_level;
end

LS74 edge_sample (
    .CLK (clk),
    .CEN(source_rise),
    .D   (sample_d),
    .PRE (1'b1),
    .CLR (sample_clr_n),
    .Q   (sampled_q),
    .QN  ()
);

task check_single_edge_sample;
    input integer high_clocks;
    input first_d;
    input later_d;
    integer i;
    begin
        @(negedge clk);
        sample_d = first_d;
        source_level = 1'b1;
        @(posedge clk);
        #1;
        check(sampled_q === first_d, "event did not sample D on source rising edge");

        sample_d = later_d;
        for (i = 1; i < high_clocks; i = i + 1) begin
            @(posedge clk);
            #1;
            check(sampled_q === first_d, "stretched source level resampled D");
        end

        @(negedge clk);
        source_level = 1'b0;
        @(posedge clk);
        #1;
    end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0, test);

    errors = 0;
    comparisons = 0;
    rst = 1'b1;
    pre_n = 1'b1;
    clr_n = 1'b0;
    source_level = 1'b0;
    source_l = 1'b0;
    sample_d = 1'b0;
    sample_clr_n = 1'b0;

    // Give the reset-less literal LS74 and the FPGA primitive the same legal
    // starting state. RESET_Q is FPGA policy and is not compared during rst.
    repeat (3) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;
    sample_clr_n = 1'b1;
    #1 compare_u148();
    clr_n = 1'b1;
    #1 compare_u148();

    hold_preset(1);
    hold_clear(1);
    hold_preset(3);
    hold_clear(5);
    hold_preset(8);
    hold_clear(8);

    check_single_edge_sample(1, 1'b1, 1'b0);
    check_single_edge_sample(2, 1'b0, 1'b1);
    check_single_edge_sample(3, 1'b1, 1'b0);
    check_single_edge_sample(8, 1'b0, 1'b1);

    check(comparisons == 40, "unexpected U148 comparison coverage count");

    if (errors == 0)
        $display("PASS: U148 FPGA primitive matches legal LS74 set/clear behavior (%0d comparisons)",
                 comparisons);
    else
        $display("FAIL: OBJDMA U148 timing contract had %0d errors", errors);
    $finish;
end

endmodule
