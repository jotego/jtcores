`timescale 1ns/1ps

module test;

wire        rst, clk;
reg  [15:0] cont1=0, cont2=0, cont3=0, cont4=0, snac1=0, snac2=0, snac3=0, snac4=0;
reg  [31:0] cont1_joy=32'h11223344, cont2_joy=32'h55667788,
            cont3_joy=32'h99aabbcc, cont4_joy=32'hddeeff01;
reg  [ 3:0] analog_en=4'b1011, snac_en=4'b0000;
reg  [31:0] snac1_joy=32'h80808080, snac2_joy=32'h80808080,
            snac3_joy=32'h80808080, snac4_joy=32'h80808080;
wire [31:0] plyr1_joy, plyr2_joy, plyr3_joy, plyr4_joy;
wire [15:0] plyr1, plyr2, plyr3, plyr4,
            joy1, joy2, joy3, joy4,
            ana_l1, ana_l2, ana_l3, ana_l4,
            ana_r1, ana_r2, ana_r3, ana_r4;
wire [ 3:0] plyr_en;

localparam [31:0] CENTRE = 32'h80808080;
localparam [15:0] A      = 16'h0010;

`include "test_tasks.vh"

initial begin
    @(posedge rst);
    @(negedge rst);
    settle();
    check_sticks(cont1_joy,CENTRE,CENTRE,CENTRE,4'b0001);
    check_ana(32'h91a2b3c4,32'd0,32'd0,32'd0);

    cont2 = A | 16'h0100;
    settle();
    cont1 = A | 16'h0200;
    settle();
    assert_msg(plyr1===16'h0110 && plyr2===16'h0210,"buttons must follow the pairing order");
    check_sticks(cont2_joy,cont1_joy,CENTRE,CENTRE,4'b0011);
    check_ana(32'hd5e6f708,32'h91a2b3c4,32'd0,32'd0);

    cont1_joy = 32'h01020304;
    cont2_joy = 32'hf0e0d0c0;
    settle();
    check_sticks(32'hf0e0d0c0,32'h01020304,CENTRE,CENTRE,4'b0011);
    check_ana(32'h70605040,32'h81828384,32'd0,32'd0);

    snac1 = A;
    settle();
    cont3 = A;
    settle();
    cont4 = A;
    settle();
    assert_msg(plyr3===A && plyr4===A,"SNAC pad and controller 3 must be paired");
    check_sticks(32'hf0e0d0c0,32'h01020304,CENTRE,cont3_joy,4'b0011);
    check_ana(32'h70605040,32'h81828384,32'd0,32'd0);

    analog_en = 4'b1111;
    settle();
    check_sticks(32'hf0e0d0c0,32'h01020304,CENTRE,cont3_joy,4'b1011);
    check_ana(32'h70605040,32'h81828384,32'd0,32'h192a3b4c);

    snac1_joy = 32'h2a3b4c5d;
    snac2_joy = 32'h11111111;
    snac_en   = 4'b0011;
    settle();
    check_sticks(32'hf0e0d0c0,32'h01020304,32'h2a3b4c5d,cont3_joy,4'b1111);
    check_ana(32'h70605040,32'h81828384,32'haabbccdd,32'h192a3b4c);

    snac1_joy = CENTRE;
    snac_en   = 4'b0010;
    settle();
    check_sticks(32'hf0e0d0c0,32'h01020304,CENTRE,cont3_joy,4'b1011);
    check_ana(32'h70605040,32'h81828384,32'd0,32'h192a3b4c);
    pass();
end

task settle;
    repeat(4) @(negedge clk);
endtask

task check_sticks(input [31:0] a,b,c,d, input [3:0] en);
begin
    if(plyr1_joy!==a || plyr2_joy!==b || plyr3_joy!==c || plyr4_joy!==d || plyr_en!==en) begin
        $display("sticks: expected %h %h %h %h %b, got %h %h %h %h %b",a,b,c,d,en,
            plyr1_joy,plyr2_joy,plyr3_joy,plyr4_joy,plyr_en);
        fail();
    end
end
endtask

task check_ana(input [31:0] a,b,c,d);
begin
    if({ana_r1,ana_l1}!==a || {ana_r2,ana_l2}!==b || {ana_r3,ana_l3}!==c || {ana_r4,ana_l4}!==d) begin
        $display("joyana: expected %h %h %h %h, got %h %h %h %h",a,b,c,d,
            {ana_r1,ana_l1},{ana_r2,ana_l2},{ana_r3,ana_l3},{ana_r4,ana_l4});
        fail();
    end
end
endtask

jtframe_test_clocks clocks(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .pxl_cen    (           ),
    .lhbl       (           ),
    .lvbl       (           ),
    .hs         (           ),
    .vs         (           ),
    .h          (           ),
    .v          (           ),
    .framecnt   (           )
);

jtframe_pocket_ctrlmux uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cont1      ( cont1     ),
    .cont2      ( cont2     ),
    .cont3      ( cont3     ),
    .cont4      ( cont4     ),
    .snac1      ( snac1     ),
    .snac2      ( snac2     ),
    .snac3      ( snac3     ),
    .snac4      ( snac4     ),
    .cont1_joy  ( cont1_joy ),
    .cont2_joy  ( cont2_joy ),
    .cont3_joy  ( cont3_joy ),
    .cont4_joy  ( cont4_joy ),
    .analog_en  ( analog_en ),
    .snac1_joy  ( snac1_joy ),
    .snac2_joy  ( snac2_joy ),
    .snac3_joy  ( snac3_joy ),
    .snac4_joy  ( snac4_joy ),
    .snac_en    ( snac_en   ),
    .plyr1      ( plyr1     ),
    .plyr2      ( plyr2     ),
    .plyr3      ( plyr3     ),
    .plyr4      ( plyr4     ),
    .plyr1_joy  ( plyr1_joy ),
    .plyr2_joy  ( plyr2_joy ),
    .plyr3_joy  ( plyr3_joy ),
    .plyr4_joy  ( plyr4_joy ),
    .plyr_en    ( plyr_en   ),
    .debug_bus  ( 8'd0      )
);

jtframe_pocket_joystick u_joystick(
    .clk_sys    ( clk         ),
    .button_map ( 24'h543210  ),
    .cont1      ( plyr1       ),
    .cont2      ( plyr2       ),
    .cont3      ( plyr3       ),
    .cont4      ( plyr4       ),
    .cont1_joy  ( plyr1_joy   ),
    .cont2_joy  ( plyr2_joy   ),
    .cont3_joy  ( plyr3_joy   ),
    .cont4_joy  ( plyr4_joy   ),
    .analog_en  ( plyr_en     ),
    .joystick1  ( joy1        ),
    .joystick2  ( joy2        ),
    .joystick3  ( joy3        ),
    .joystick4  ( joy4        ),
    .joyana_l1  ( ana_l1      ),
    .joyana_l2  ( ana_l2      ),
    .joyana_l3  ( ana_l3      ),
    .joyana_l4  ( ana_l4      ),
    .joyana_r1  ( ana_r1      ),
    .joyana_r2  ( ana_r2      ),
    .joyana_r3  ( ana_r3      ),
    .joyana_r4  ( ana_r4      )
);

endmodule
