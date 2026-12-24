/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 0, rd_n = 1, wr_n = 1, mreq_n = 1, rfsh_n = 1, busak_n = 1;
reg m1_n = 1, iorq_n = 1;
`ifdef ARGUS_GATE_TEST
reg [8:0] v = 9'd220;
wire irq_a = v[7], vec4 = !v[8];
`else
reg irq_a = 0, vec4 = 0;
`endif
reg [15:0] addr = 0;
reg [7:0] dout = 0;
wire [16:0] rom_addr;
wire [7:0] vector;
wire [2:0] bank;
wire rom_cs, port_cs, ram_cs, video_cs, bank_cs, flip_cs, snd_cs, int_n, ack;
wire [6:0] selects = {rom_cs, ram_cs, port_cs, video_cs, bank_cs, flip_cs, snd_cs};

jtargus_bus uut_bus(.*);
jtargus_irq uut_irq(.*);

`ifdef ARGUS_GATE_TEST
wire ref_int_n, ref_ack, high_page, candidate_inputs, periph_page;
reg list_req_n = 1, wait_clk = 0;
wire ref_busrq_n, ref_wait_n, ref_db_dir, ref_addr_dir, ref_ram_enable;
reg [10:0] counters = 0;
wire [12:0] ref_ram_addr;
wire [1:0] ref_ram_ctrl, dip_select;
wire [2:0] ref_grant_n;
wire [7:0] ref_vector;
wire [2:0] candidate_ctrl, candidate_pages;
wire [3:0] ce;
wire [14:0] chip_addr[0:3];
`include "cpu.vh"
`endif

task automatic tick;
    #2 clk = 1;
    #2 clk = 0;
endtask

`ifdef ARGUS_GATE_TEST
task automatic sample_wait;
    #1 wait_clk = 1;
    #1 wait_clk = 0;
endtask

task automatic check_irq(input reg m, i, expected_n);
    reg [7:0] expected_vector;
    m1_n = m;
    iorq_n = i;
    tick();
    sample_wait();
    if (!ref_wait_n) $fatal(1, "FAIL WAIT without /MREQ at V%0d", v);
    expected_vector = v < 9'd256 ? 8'hd7 : 8'hcf;
    if ({int_n, ack, vector} !== {expected_n, !(m || i), expected_vector} ||
        {ref_int_n, ref_ack, ref_vector} !== {expected_n, !(m || i), expected_vector})
        $fatal(1, "FAIL IC38, IC14, IC19, IC47 or IC34 at V%0d, /M1=%b /IORQ=%b", v, m, i);
endtask

task automatic check_raster_irq;
    reg pending;
    mreq_n = 1;
    repeat (2) sample_wait();
    check_irq(0, 0, 1);
    check_irq(1, 1, 1);
    for (int frame = 0; frame < 2; frame++) begin
        pending = 0;
        for (int step = 1; step <= 292; step++) begin
            v = v == 9'd511 ? 9'd220 : v + 9'd1;
            pending = pending || v == 9'd384 || v == 9'd220;
            check_irq(1, 1, !pending);
            if ((v == 9'd384 && frame == 0) || v == 9'd220) begin
                check_irq(0, 1, 0);
                check_irq(1, 0, 0);
                check_irq(0, 0, 1);
                check_irq(1, 1, 1);
                pending = 0;
            end
        end
    end
    $display("PASS V384 and V220 interrupt requests, acknowledge and live vectors across both V8 edges");
endtask
`else
task automatic irq_step(input reg a, b, m, i, expected_n);
    irq_a = a;
    vec4 = b;
    m1_n = m;
    iorq_n = i;
    tick();
    if (int_n !== expected_n || ack !== !(m || i) || vector !== (b ? 8'hd7 : 8'hcf))
        $fatal(1, "FAIL request, acknowledge or live vector");
endtask
`endif

task automatic program_bank(input reg [2:0] value);
    reg [2:0] old_bank;
    old_bank = bank;
    addr = 16'hc202;
    dout = {5'b10101, value};
    mreq_n = 0;
    wr_n = 0;
    rd_n = 1;
    repeat (3) tick();
    if (bank !== old_bank || !bank_cs) $fatal(1, "FAIL early bank switch");
    wr_n = 1;
    tick();
    dout = ~dout;
    if (bank !== value || bank_cs) $fatal(1, "FAIL bank clock");
endtask

task automatic access_check(input reg [15:0] a, input reg [2:0] page);
    reg [16:0] offset;
    addr = a;
    #1;
    if (rom_cs !== (a < 16'h8000 || (a < 16'hc000 && page < 6)))
        $fatal(1, "FAIL ROM enable %h bank %d", a, page);
    offset = {1'b0,a} + (a[15] ? {page,14'b0} : 17'b0);
    if (rom_cs && rom_addr !== offset) $fatal(1, "FAIL EPROM offset");
    if (ram_cs !== (a >= 16'he000)) $fatal(1, "FAIL RAM page");
    if (port_cs !== (!rd_n && a >= 16'hc000 && a < 16'hc100) ||
        video_cs !== (a >= 16'hc300 && a < 16'he000) ||
        snd_cs !== (!wr_n && (a & 16'hff03) == 16'hc200) ||
        flip_cs !== (!wr_n && (a & 16'hff03) == 16'hc201) ||
        bank_cs !== (!wr_n && (a & 16'hff03) == 16'hc202))
        $fatal(1, "FAIL peripheral selects %h", a);
    if (!$onehot0(selects)) $fatal(1, "FAIL decode overlap");
`ifdef ARGUS_GATE_TEST
    if (ref_ram_addr !== a[12:0] || ref_ram_ctrl !== {wr_n, rd_n})
        $fatal(1, "FAIL IC81 address or strobes in CPU cycle");
    if (rom_cs !== (|ce) || !$onehot0(ce) || ram_cs !== high_page || ram_cs !== ref_ram_enable ||
        periph_page !== (a >= 16'hc000 && a < 16'he000))
        $fatal(1, "FAIL gate select addr=%h bank=%d selects=%b ce=%b", a, page, selects, ce);
    if (candidate_pages !== {a[15:11] == 5'b11011, a[15:11] == 5'b11010, a[15:11] == 5'b11001})
        $fatal(1, "FAIL candidate video pages at %h", a);
    if ({port_cs, bank_cs, flip_cs, snd_cs} !== {candidate_inputs, candidate_ctrl})
        $fatal(1, "FAIL candidate peripheral decode at %h", a);
    if (dip_select !== {port_cs && a[2:0] == 3'd4, port_cs && a[2:0] == 3'd3})
        $fatal(1, "FAIL IC36 DIP decode at %h", a);
    for (int j = 0; j < 4; j++)
        if (ce[j] && rom_addr !== {j[1:0],chip_addr[j]})
            $fatal(1, "FAIL physical EPROM or offset at %h", a);
`endif
endtask

`ifdef ARGUS_GATE_TEST
task automatic memory_wait_check(input reg [15:0] a, input reg r, w);
    {rd_n, wr_n} = {r, w};
    mreq_n = 1;
    repeat (2) sample_wait();
    mreq_n = 0;
    access_check(a, 0);
    if (!ref_wait_n) $fatal(1, "FAIL WAIT changed before sampling /MREQ at %h", a);
    sample_wait();
    if (ref_wait_n) $fatal(1, "FAIL WAIT missing on falling /MREQ at %h", a);
    repeat (2) begin
        sample_wait();
        if (!ref_wait_n) $fatal(1, "FAIL WAIT held during /MREQ at %h", a);
    end
    mreq_n = 1;
    repeat (2) begin
        sample_wait();
        if (!ref_wait_n) $fatal(1, "FAIL WAIT on rising /MREQ at %h", a);
    end
    {rd_n, wr_n} = 2'b11;
endtask
`endif

initial begin
`ifdef ARGUS_GATE_TEST
    for (int i = 0; i < 32; i++) begin
        {list_req_n, busak_n, rd_n} = i[4:2];
        for (int j = 1; j >= 0; j--) begin
            mreq_n = i[j];
            sample_wait();
        end
        #1;
        if (ref_busrq_n !== list_req_n || ref_grant_n !== {3{busak_n}} ||
            ref_addr_dir !== busak_n || ref_ram_enable !== !busak_n ||
            ref_db_dir !== (!busak_n || rd_n) || ref_wait_n !== !(i[1] && !i[0]))
            $fatal(1, "FAIL bus request, grant, IC33 direction or WAIT for %b", i[4:0]);
        mreq_n = !i[0];
        #1;
        if (ref_wait_n !== !(i[1] && !i[0]))
            $fatal(1, "FAIL WAIT changed before sampling IC4.2");
        sample_wait();
        if (ref_wait_n !== !i[0])
            $fatal(1, "FAIL WAIT pulse width");
    end
    $display("PASS 32 request, grant, read and sampled WAIT combinations");
    busak_n = 0;
    wr_n = 0;
    rd_n = 1;
    for (int i = 0; i < 2048; i++) begin
        counters = i[10:0];
        addr = {3'b000, 2'b01, ~counters};
        #1;
        if (!ref_ram_enable || ref_ram_ctrl !== 2'b10 || ref_ram_addr !== {2'b10, counters})
            $fatal(1, "FAIL IC94/96 to IC93/95 DMA read at %h", counters);
    end
    busak_n = 1;
    wr_n = 1;
    addr = 0;
    $display("PASS 2048 DMA addresses and RAM strobes");
`endif
    #1 rst = 1;
    tick();
    rst = 0;
`ifdef ARGUS_GATE_TEST
    check_raster_irq();
    memory_wait_check(16'h0000, 0, 1);
    memory_wait_check(16'h8000, 0, 1);
    memory_wait_check(16'hc003, 0, 1);
    memory_wait_check(16'hc004, 0, 1);
    memory_wait_check(16'hc200, 1, 0);
    memory_wait_check(16'hc800, 1, 0);
    memory_wait_check(16'he000, 0, 1);
    memory_wait_check(16'hffff, 1, 0);
    rfsh_n = 0;
    mreq_n = 0;
    sample_wait();
    if (ref_wait_n || selects !== 0) $fatal(1, "FAIL /MREQ during refresh");
    sample_wait();
    if (!ref_wait_n || selects !== 0) $fatal(1, "FAIL WAIT pulse width during refresh");
    mreq_n = 1;
    rfsh_n = 1;
    $display("PASS sampled WAIT on ROM, DIP, sound, video, work RAM and refresh");
`else
    irq_step(0,0,0,0,1);
    irq_step(1,0,1,1,0);
    irq_step(0,0,0,1,0);
    irq_step(0,0,1,0,0);
    irq_step(0,0,0,0,1);
    irq_step(0,1,1,1,0);
    irq_step(1,1,1,1,0);
    irq_step(1,0,0,0,1);
    irq_step(1,1,0,0,1);
    irq_step(1,1,1,1,1);
    irq_step(0,0,1,1,1);
`endif
    for (int k = 0; k < 8; k++) begin
        program_bank(k[2:0]);
        rd_n = 0;
`ifdef ARGUS_GATE_TEST
        for (int i = 0; i < 65536; i++) access_check(i[15:0], k[2:0]);
`else
        for (int i = 0; i < 65536; i += 256) begin
            access_check(i[15:0], k[2:0]);
            access_check(i[15:0]+16'd255, k[2:0]);
        end
`endif
        rd_n = 1;
        wr_n = 0;
        dout = k[7:0];
        for (int i = 32'hc000; i < 32'he000; i++) access_check(i[15:0], k[2:0]);
        wr_n = 1;
        tick();
    end
    for (int k = 0; k < 3; k++) begin
        busak_n = k != 0;
        mreq_n  = k == 1;
        rfsh_n  = k != 2;
        for (int i = 0; i < 65536; i += 256) begin
            addr = i[15:0]+16'd2;
            wr_n = 0;
            tick();
            if (selects !== 0 || bank !== 7) $fatal(1, "FAIL inhibited write");
`ifdef ARGUS_GATE_TEST
            if (busak_n && candidate_pages !== 0) $fatal(1, "FAIL inhibited write page");
            if (ref_ram_enable !== !busak_n || ref_addr_dir !== busak_n)
                $fatal(1, "FAIL IC81 select or address direction during grant, idle or refresh");
`endif
            wr_n = 1;
            rd_n = 0;
            tick();
            if (selects !== 0 || bank !== 7) $fatal(1, "FAIL inhibited read");
`ifdef ARGUS_GATE_TEST
            if (busak_n && candidate_pages !== 0) $fatal(1, "FAIL inhibited read page");
`endif
            rd_n = 1;
        end
    end
    rst = 1;
    tick();
    if (bank !== 0 || !int_n) $fatal(1, "FAIL reset");
    $display("PASS Argus ROM, banking, controls, refresh, bus ownership and interrupts");
    $finish;
end

endmodule
