// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the four JTFRAME request ports through both W9825G6KH devices.
`timescale 1ns/1ps
module sdram_tb #(
    parameter HF=1, AW=23, AP=0, BL0=2, BL1=4,
    parameter real ACCESS=6.0, PHASE=135.0
);
    localparam real TCK = 1.0e9 / `JTFRAME_MCLK;

    // Check elaboration independently of the 1 ps simulator resolution.
    initial begin
        if (dut.TRP != $ceil(15.0/TCK) || dut.TRCD != $ceil(15.0/TCK) ||
            dut.TRAS != $ceil(42.0/TCK) || dut.TRC != $ceil(60.0/TCK) ||
            dut.MIN_OPEN < dut.TRAS || dut.MIN_OPEN + dut.TRP < dut.TRC ||
            dut.POWER_CYCLES != $ceil(200000.0/TCK))
            $fatal(1,"SDRAM timing at %0d Hz",`JTFRAME_MCLK);
    end
    bit clk, rst=1, rfsh, prog_en=1, prog_wr, prog_rd;
    bit [1:0] prog_ba;
    bit [AW-1:0] prog_addr;
    bit [15:0] prog_din;
    bit [3:0] rd, wr;
    bit [AW-1:0] address [0:3];
    bit [1:0] mask;
    wire init, prog_ack, prog_dst, prog_rdy, prog_dok;
    wire [3:0] ack, dst, rdy, dok;
    wire [1:0] cs_n, ba, dqm;
    wire [12:0] addr;
    wire cke, ras_n, cas_n, we_n;
    wire [15:0] dq, dout;
    always #(TCK/2) clk = !clk;
    wire #(TCK*PHASE/360.0) dram_clk = clk;
    // Match the extra half-cycle input sampling at high frequency.
    reg [15:0] sample, fast_data;
    always @(negedge clk) sample <= dq;
    always @(posedge clk) fast_data <= sample;
    wire [15:0] result = HF ? fast_data : dout;

    jtframe_gamebub_sdram #(
        .AW(AW), .HF(HF), .SHIFTED(!HF), .BA0_AUTOPRECH(AP),
        .BA0_LEN(16), .BA1_LEN(16*BL0), .BA2_LEN(32), .BA3_LEN(16*BL1)
    ) dut(
        .clk, .clk_dq(clk), .rst, .rfsh, .init,
        .prog_en, .prog_addr, .prog_ba, .prog_wr, .prog_rd, .prog_din, .prog_dsn(2'b00),
        .prog_ack, .prog_rdy, .prog_dst, .prog_dok,
        .rd, .wr, .ack, .dst, .dok, .rdy, .dout,
        .ba0_addr(address[0]), .ba1_addr(address[1]), .ba2_addr(address[2]), .ba3_addr(address[3]),
        .ba0_din(16'hface), .ba1_din(16'd0), .ba2_din(16'd0), .ba3_din(16'd0),
        .ba0_dsn(mask), .ba1_dsn(2'b11), .ba2_dsn(2'b11), .ba3_dsn(2'b11),
        .sdram_dq(dq), .sdram_ncs(cs_n), .sdram_cke(cke), .sdram_ba(ba), .sdram_a(addr),
        .sdram_dqml(dqm[0]), .sdram_dqmh(dqm[1]), .sdram_nras(ras_n), .sdram_ncas(cas_n), .sdram_nwe(we_n)
    );
    for (genvar i=0; i<2; i++) begin : chips
        w9825g6kh #(.TCK(TCK), .ACCESS(ACCESS)) ram(
            .clk(dram_clk), .cke, .cs_n(cs_n[i]), .ras_n, .cas_n, .we_n, .addr, .ba, .dqm, .dq
        );
    end

    integer activates=0, refreshes=0, transfers=0, modes=0;
    bit [7:0] opened;
    bit overlap;
    bit [1:0] prev_act, prev_write, prev_bank;
    wire [2:0] cmd = {ras_n,cas_n,we_n};
    wire [2:0] slot = {cs_n[0],ba};
    int cycle=0, earliest_act [0:7];
    always @(posedge dram_clk) if (!rst) begin
        // Check the two-clock limits at the pins without rounding to ns.
        cycle++;
        prev_act <= cmd==3'b011 ? ~cs_n : 0;
        prev_write <= cmd==3'b100 ? ~cs_n : 0;
        prev_bank <= ba;
        case (cmd)
            3'b000: begin
                if (cs_n !== (modes==0 ? 2'b10 : 2'b01) ||
                    addr !== ((modes==0 ? BL0 : BL1)==4 ? 13'h222 : 13'h221))
                    $fatal(1,"Unexpected mode on chip %0d CS=%b mode=%h",modes,cs_n,addr);
                modes++;
            end
            3'b001: begin
                if (cs_n !== 0) $fatal(1,"Missing broadcast");
                refreshes++;
            end
            3'b010: begin
                if (refreshes==0 && cycle < $ceil(200000.0/TCK))
                    $fatal(1,"PRE before power-up delay");
                if (|(prev_write & ~cs_n) && (addr[10] || ba==prev_bank))
                    $fatal(1,"PRE one clock after WRITE");
            end
            3'b011: begin
                if (|(prev_act & ~cs_n)) $fatal(1,"Consecutive ACT on one chip");
                if (cs_n !== 1 && cs_n !== 2) $fatal(1,"Bad ACT select");
                if (cycle < earliest_act[slot]) $fatal(1,"ACT before write recovery and tRP");
                opened[slot] = 1;
                activates++;
                if (|dst || |dok) overlap = 1;
            end
            3'b100,3'b101: begin
                if (cs_n !== 1 && cs_n !== 2) $fatal(1,"Bad CAS select");
                if (!we_n && addr[10]) earliest_act[slot] = cycle + 2 + $rtoi($ceil(15.0/TCK));
                if (prog_en && slot !== {prog_ba,prog_addr[9]})
                    $fatal(1,"Programming BA%0d address %h selects CS=%b bank=%d",prog_ba,prog_addr,cs_n,ba);
                if (!prog_en && ack !== (4'b0001 << {cs_n[0],ba[1]}))
                    $fatal(1,"ACK %b selects CS=%b bank=%d",ack,cs_n,ba);
                transfers++;
            end
        endcase
    end

    function automatic [15:0] pattern(input integer b, page, beat);
        pattern = 16'h1000 + (b<<8) + (page<<4) + beat;
    endfunction

    task automatic read_page(input integer b, page);
        integer words;
        words = b==0 ? 1 : b==1 ? BL0 : b==2 ? 2 : BL1;
        @(negedge clk);
        address[b] = page << 9;
        rd[b] = 1;
        do @(negedge clk); while (!ack[b]);
        rd[b] = 0;
        do @(negedge clk); while (!dst[b]);
        for (integer j=0; j<words; j++) begin
            if (result !== pattern(b,page,j) || rdy[b] !== (j==words-1) || dst[b] !== (j==0))
                $fatal(1,"BA%0d page %0d beat %0d data %h expected %h DST %b RDY %b",
                    b,page,j,result,pattern(b,page,j),dst[b],rdy[b]);
            if (dok[b]!==1) $fatal(1,"BA%0d missing DOK on beat %0d",b,j);
            @(negedge clk);
        end
        if (dok[b]!==0) $fatal(1,"BA%0d late DOK",b);
    endtask

    task automatic masked_write;
        @(negedge clk);
        address[0] = 0;
        mask = 2'b10;
        wr[0] = 1;
        do @(negedge clk); while (!ack[0]);
        wr[0] = 0;
        wait(rdy[0]);
    endtask

    task automatic read_all(input integer page);
        fork
            read_page(0,page);
            read_page(1,page);
            read_page(2,page);
            read_page(3,page);
        join
    endtask

    // Let BA2 request its first word immediately after the first REF.
    // An uninterrupted batch would make it wait for eight more tRFCs.
    task automatic check_refresh_latency;
        integer first, started, gap, max_gap;
        first = refreshes + 1;
        @(negedge clk);
        rfsh = 1;
        @(negedge clk);
        rfsh = 0;
        wait(refreshes==first);
        started = cycle;
        fork
            read_page(2,0);
            begin
                wait(ack[2]);
                if (refreshes!=first) $fatal(1,"BA2 blocked by multiple refreshes");
                wait(dst[2]);
                @(negedge clk);
                // tRFC + tRCD + read pipeline, at most 12 clocks at pll7159.
                if (cycle-started > dut.TRC+dut.TRCD+2+HF)
                    $fatal(1,"BA2 first word took %0d clocks after REF",cycle-started);
            end
            begin
                // A vertical blank edge can coincide with refresh recovery.
                @(negedge clk);
                rfsh = 1;
                @(negedge clk);
                rfsh = 0;
            end
        join
        // Do not offer idle slots. Both batches must complete, with room
        // for data between refreshes, even if BA2 never drops its request.
        gap = 0;
        max_gap = 0;
        rd[2] = 1;
        repeat (1500) begin
            @(negedge clk);
            gap++;
            if (ack[2]) gap = 0;
            if (gap > max_gap) max_gap = gap;
            if (dst[2] && result!==pattern(2,0,0)) $fatal(1,"BA2 data across refresh");
        end
        rd[2] = 0;
        if (refreshes!=first+17 || max_gap>BL1+dut.TRP+dut.TRC+dut.TRCD+3)
            $fatal(1,"Refresh under load: %0d commands, longest BA2 gap %0d",refreshes-first+1,max_gap);
    endtask

    initial begin
        repeat (8) @(negedge clk);
        rst = 0;
        wait(!init);
        if ($realtime<200000 || refreshes!=8 || modes!=2) $fatal(1,"Power-up sequence");
        for (integer b=0; b<4; b++) for (integer p=0; p<4; p++)
            for (integer i=0; i<4; i++) begin
                @(negedge clk);
                prog_wr = 1;
                prog_ba = b;
                prog_addr = (p<<9)+i;
                prog_din = pattern(b,p,i);
                do @(negedge clk); while (!prog_ack);
                prog_wr = 0;
            end
        @(negedge clk);
        prog_rd = 1;
        prog_addr = 0;
        do @(negedge clk); while (!prog_ack);
        prog_rd = 0;
        wait(prog_dst);
        @(negedge clk);
        if (prog_dok!==1 || prog_rdy!==0 || result !== pattern(3,0,0)) $fatal(1,"Program read first word");
        @(negedge clk);
        if (prog_dok!==1 || prog_rdy!==1 || result !== pattern(3,0,1)) $fatal(1,"Program read last word");
        @(negedge clk);
        if (prog_dok!==0) $fatal(1,"Late programming DOK");
        prog_en = 0;
        opened = 0;
        activates = 0;
        transfers = 0;
        read_all(0);
        read_all(1);
        read_all(0);
        if (opened!==8'hff || activates!=8+AP || transfers!=12)
            $fatal(1,"Open row reuse %h ACT %0d CAS %0d",opened,activates,transfers);
        // Force a previous BA1 grant, then request four open rows at once.
        // Each read reserves the full physical burst, even for a shorter
        // logical request. Switching from BA1 to BA2 costs one extra clock.
        if (!AP) begin
            read_page(1,0);
            fork
                read_all(0);
                begin
                    wait(ack!=0);
                    @(negedge clk);
                    if (ack!==1) $fatal(1,"BA0 priority");
                    repeat (BL0) @(negedge clk);
                    if (ack!==2) $fatal(1,"BA1 priority or BL0 spacing");
                    repeat (BL0+1) @(negedge clk);
                    if (ack!==4) $fatal(1,"BA2 priority or chip turnaround");
                    repeat (BL1) @(negedge clk);
                    if (ack!==8) $fatal(1,"BA3 priority or BL1 spacing");
                end
            join
        end
        transfers = 0;
        // Sustain independent traffic through row changes and a refresh.
        fork
            begin
                for (integer i=0; i<16; i++) read_page(0,i%4);
            end
            begin
                for (integer i=0; i<16; i++) read_page(1,(i+1)%4);
            end
            begin
                for (integer i=0; i<16; i++) read_page(2,(i+2)%4);
            end
            begin
                for (integer i=0; i<16; i++) read_page(3,(i+3)%4);
            end
            begin
                repeat (36) @(negedge clk);
                rfsh = 1;
                @(negedge clk);
                rfsh = 0;
            end
        join
        // Refresh can yield to the final read and finish after it.
        wait(refreshes==17);
        if (!overlap || refreshes!=17 || transfers!=64)
            $fatal(1,"Overlap %b refresh %0d transfers %0d",overlap,refreshes,transfers);
        // A stream of reads must leave room for a masked write.
        fork
            begin
                repeat (8) read_page(1,1);
            end
            begin
                repeat (8) read_page(2,2);
            end
            begin
                repeat (8) read_page(3,3);
            end
            begin
                wait(|dst);
                masked_write();
                if (transfers>=88) $fatal(1,"Write starved by reads");
            end
        join
        if (transfers!=89) $fatal(1,"Missing or repeated transfer");
        @(negedge clk);
        rd[0] = 1;
        do @(negedge clk); while (!ack[0]);
        rd[0] = 0;
        do @(negedge clk); while (!rdy[0]);
        if (result!==16'h10ce) $fatal(1,"Byte mask readback %h",result);
        check_refresh_latency();
        $display("PASS Game Bub SDRAM %0d Hz AW=%0d HF=%0d AP=%0d BL=%0d/%0d tAC=%0.1f ns",
            `JTFRAME_MCLK,AW,HF,AP,BL0,BL1,ACCESS);
        $finish;
    end
    initial #1000000 $fatal(1,"Timeout");
endmodule
