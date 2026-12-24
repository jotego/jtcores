/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

`ifdef ARGUS_TIMING
module argus_copy_timing #(
    parameter integer ACCESS = 150,
    parameter integer PROP = 12,
    parameter integer SETUP = 40,
    parameter bit LOAD_MSB = 1,
    parameter bit HOLD_CLEAR = 0
);

reg clk = 0, cpu_oe = 1, cpu_dir = 1, grant_n = 1, v_clear_n = 1;
reg load_n = 1, write_n = 1;
wire [3:0] phase, lo, hi;
wire [6:0] index = {hi[2:0], lo};
wire [12:0] source = {2'b10, index, phase};
wire [9:0] destination = {index, phase[2:0]};
wire [12:0] a, ba;
wire [7:0] d, bd, od;
wire carry84, carry97, carry83, preset_n, list_req_n;
wire [5:0] buffers;
wire busrq_n = buffers[0];
wire obj_en_n = buffers[4];
wire #10 advance = carry84;
wire #10 reload_n = !advance && load_n;
wire #10 obj_cnt = !(phase[2:0] == 7 && !phase[3]);
wire #10 db_en_n = buffers[1];
wire #(PROP,PROP,25) buf_rd_n = !obj_en_n ? 1'b0 : 1'bz;
wire #(PROP,PROP,25) rd_n = !cpu_dir ? buf_rd_n : 1'bz;
wire #10 cs_n = grant_n;
reg [7:0] list[0:1023];
integer period_ns, guard_ns, min_setup, n, errors, bad_data, bad_owner, bad_address, bad_end;
time last_data;

function automatic [7:0] pattern(input [12:0] addr);
    pattern = addr[7:0] ^ {addr[12:8],addr[11:9]} ^ 8'h59;
endfunction

assign a = cpu_oe ? 13'h123 : 13'bz;
assign #(PROP,PROP,25) ba = cpu_dir ? a : 13'bz;
assign #(PROP,PROP,25) a = !cpu_dir ? ba : 13'bz;
assign #(PROP,PROP,25) ba = !obj_en_n ? source : 13'bz;
assign #(ACCESS,ACCESS,50) d = !cs_n && !rd_n ? pattern(a) : 8'bz;
assign #(PROP,PROP,25) bd = !db_en_n ? d : 8'bz;
assign #(PROP,PROP,25) od = !obj_en_n ? bd : 8'bz;

always @(od) last_data = $time;

jt74161 ic84(
    .cet  ( obj_cnt  ),
    .cep  ( obj_cnt  ),
    .ld_b ( reload_n ),
    .clk  ( clk      ),
    .cl_b ( 1'b1     ),
    .d    ( 4'hb     ),
    .q    ( phase    ),
    .ca   ( carry84  ),
    .VDD  ( 1'b1     ),
    .VSS  ( 1'b0     )
);

jt74161 ic97(
    .cet  ( advance ),
    .cep  ( advance ),
    .ld_b ( load_n  ),
    .clk  ( clk     ),
    .cl_b ( 1'b1    ),
    .d    ( 4'h0    ),
    .q    ( lo      ),
    .ca   ( carry97 ),
    .VDD  ( 1'b1    ),
    .VSS  ( 1'b0    )
);

jt74161 ic83(
    .cet  ( carry97 ),
    .cep  ( carry97 ),
    .ld_b ( load_n  ),
    .clk  ( clk     ),
    .cl_b ( 1'b1    ),
    .d    ( {LOAD_MSB,3'h2} ),
    .q    ( hi      ),
    .ca   ( carry83 ),
    .VDD  ( 1'b1    ),
    .VSS  ( 1'b0    )
);

jt7474 ic113(
    .d1    ( 1'b0    ), .d2    ( carry83   ),
    .pr1_b ( 1'b1    ), .pr2_b ( 1'b1      ),
    .cl1_b ( 1'b1    ), .cl2_b ( 1'b1      ),
    .clk1  ( clk     ), .clk2  ( clk       ),
    .q1    (         ), .q2    (           ),
    .q1_b  (         ), .q2_b  ( preset_n  ),
    .VDD   ( 1'b1    ), .VSS   ( 1'b0      )
);

jt7474 ic98(
    .d1    ( 1'b0    ), .d2    ( 1'b0       ),
    .pr1_b ( 1'b1    ), .pr2_b ( preset_n   ),
    .cl1_b ( 1'b1    ), .cl2_b ( v_clear_n  ),
    .clk1  ( clk     ), .clk2  ( 1'b0       ),
    .q1    (         ), .q2    ( list_req_n ),
    .q1_b  (         ), .q2_b  (            ),
    .VDD   ( 1'b1    ), .VSS   ( 1'b0       )
);

jt74367 ic46(
    .A     ( {1'b0, grant_n, 2'b00, grant_n, list_req_n} ),
    .Y     ( buffers ),
    .oe1_b ( 1'b0    ),
    .oe2_b ( 1'b0    ),
    .VDD   ( 1'b1    ),
    .VSS   ( 1'b0    )
);

always @(posedge write_n) begin
    if (!grant_n) begin
        list[destination] = od;
        if ($time-last_data < min_setup) min_setup = $time-last_data;
        if ($time-last_data < SETUP) errors++;
    end
end

initial begin
    period_ns = 333;
    guard_ns = 80;
    if ($value$plusargs("period=%d",period_ns)) begin end
    if ($value$plusargs("guard=%d",guard_ns)) begin end
    errors = 0;
    bad_data = 0;
    bad_owner = 0;
    bad_address = 0;
    bad_end = 0;
    min_setup = 100000;
    #35 v_clear_n = 0;
    #65;
    if (busrq_n !== 0) $fatal(1, "Missing request");
    if (ba !== 13'h123) $fatal(1, "CPU bus before grant");
    cpu_oe = 0;
    #40;
    grant_n = 0;
    cpu_dir = 0;
    load_n = 0;
    #80;
    if (!HOLD_CLEAR) v_clear_n = 1;
    for (n = 0; n < 480; n++) begin
        clk = 1;
        #40 clk = 0;
        load_n = 1;
        #40;
        if (a !== 13'h120b + 16*(n/5) + n%5 ||
            destination !== 10'h103 + 8*(n/5) + n%5) bad_address++;
        if (carry83 !== (n == 479)) bad_end++;
        if (busrq_n !== 0) $fatal(1, "Premature release at %0d", n);
        write_n = 0;
        #(period_ns-92) write_n = 1;
        #12;
        if (list[destination] !== pattern(source)) bad_data++;
    end
    clk = 1;
    #40 clk = 0;
    #40;
    if (HOLD_CLEAR) begin
        if (preset_n !== 0 || v_clear_n !== 0) $fatal(1, "Missing asynchronous conflict");
        $display("CONTROL simultaneous preset and clear on IC98B");
        $finish;
    end
    if (!LOAD_MSB) begin
        if (busrq_n !== 0 || bad_end != 1 || bad_address != 0) $fatal(1, "Unexpected terminal carry");
        $display("CONTROL low preload bit, 480 correct addresses without release");
        $finish;
    end
    if (busrq_n !== 1) $fatal(1, "Missing release after last write");
    grant_n = 1;
    #(guard_ns);
    cpu_dir = 1;
    cpu_oe = 1;
    #1;
    if (a !== 13'h123) bad_owner++;
    #14;
    if (a !== 13'h123 || ba !== 13'h123) bad_owner++;
    #60;
    if (ba !== 13'h123) $fatal(1, "CPU bus after release");
    clk = 1;
    #40 clk = 0;
    #40;
    if (preset_n !== 1 || busrq_n !== 1) $fatal(1, "Request did not stay released");
    v_clear_n = 0;
    #60;
    if (busrq_n !== 0) $fatal(1, "IC98B did not request the next transfer");
    $display("RESULT period=%0d access=%0d guard=%0d min_setup=%0d setup_errors=%0d data_errors=%0d address_errors=%0d end_errors=%0d release_errors=%0d",
        period_ns, ACCESS, guard_ns, min_setup, errors, bad_data, bad_address, bad_end, bad_owner);
    $finish;
end

endmodule
`endif
