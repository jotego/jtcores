// SPDX-License-Identifier: GPL-3.0-or-later
// Winbond W9825G6KH-6 (Rev A05, AC characteristics). The JTFRAME
// 4 x 8192 x 512 x 16 model decodes the actual mode register and bursts.
`timescale 1ns/1ps
module w9825g6kh #(parameter real TCK=10.4167, ACCESS=6.0) (
    input wire clk, cke, cs_n, ras_n, cas_n, we_n,
    input wire [12:0] addr,
    input wire [1:0] ba, dqm,
    inout wire [15:0] dq
);
    // The shared model checks command spacing. Verilator does not execute
    // specify blocks, so check the pin setup and hold windows explicitly.
    realtime control_changed, data_changed, sampled, written;
    always @(cs_n, ras_n, cas_n, we_n, ba, addr, dqm, cke) begin
        if (sampled > 0 && $realtime - sampled < 0.8) $fatal(1, "%m control hold at %t", $realtime);
        control_changed = $realtime;
    end
    always @(dq) begin
        if (written > 0 && $realtime - written < 0.8) $fatal(1, "%m write hold at %t", $realtime);
        data_changed = $realtime;
    end
    always @(posedge clk) if (cke && !cs_n) begin
        if ($realtime - control_changed < 1.5) $fatal(1, "%m control setup at %t", $realtime);
        sampled = $realtime;
        if ({ras_n,cas_n,we_n} == 3'b100 && dqm != 3) begin
            if ($realtime - data_changed < 1.5) $fatal(1, "%m write setup at %t", $realtime);
            written = $realtime;
        end
    end

    initial if (TCK < 7.5 || ACCESS < 3.0 || ACCESS > 6.0)
        $fatal(1, "%m invalid W9825G6KH-6 CL2 timing");

    // The shared model uses integer-ns $time. Round clock-based delays
    // down once, including the second write recovery clock after the
    // model starts auto-precharge. The pin test also counts whole cycles.
    localparam integer TWO_CLOCKS = $rtoi(2.0*TCK);
    mt48lc16m16a2 #(
        .tAC(ACCESS), .tOH(3.0), .tHZ(6.0), .tMRD(2.0),
        .tRAS(42.0), .tRASmax(100000), .tRC(60.0), .tRFC(60.0),
        .tRCD(15.0), .tRP(15.0), .tRRD(TWO_CLOCKS),
        .tWRa($rtoi(TCK)), .tWRm(TWO_CLOCKS)
    ) memory (
        .Clk(clk), .Cke(cke), .Cs_n(cs_n), .Ras_n(ras_n), .Cas_n(cas_n), .We_n(we_n),
        .Addr(addr), .Ba(ba), .Dqm(dqm), .Dq(dq),
        .downloading(1'b0), .VS(1'b0), .frame_cnt(32'd0)
    );
endmodule
