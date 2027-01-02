module jtframe_dual_ram32 #(parameter AW=10)(
    input             clk0,
    input      [31:0] data0,
    input    [AW-1:2] addr0,
    input      [ 3:0] we0,
    output     [31:0] q0,
    input             clk1,
    input      [31:0] data1,
    input    [AW-1:2] addr1,
    input      [ 3:0] we1,
    output     [31:0] q1
);

endmodule
