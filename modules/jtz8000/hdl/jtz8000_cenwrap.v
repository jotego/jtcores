/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-11-2026 */

// Absorbs memory latency outside the core. When the core reaches the data
// step of a memory transaction (bcap) and the memory has not answered (ok
// low), the step enable is held. Each nominal enable lost that way is counted
// and replayed later, so the CPU keeps its average speed. The core needs an
// idle clock between enables, so a replay only goes on a clock with no enable
// before or after it. cen_in is delayed by one clock to see the next one. With
// cen_in at clk/4 there is one replay slot per nominal enable; at clk/2 there
// is none and lost enables only add up until ovf.
// ovf goes high and stays high until reset when the CPU has lost time for good:
// the debt cannot be stored, a step is lost while the nominal enable comes more
// often than every 4 clocks (no replay slot), or the core dropped an enable
// (drop: two enables on consecutive clocks). Board WAIT states are different: they reach
// the core through bwait and extend the bus cycle as on the real CPU.

module jtz8000_cenwrap #(parameter MW=6)(
    input       rst,
    input       clk,
    input       cen_in,     // nominal step enable, four per CPU clock
    input       bcap,
    input       rd,
    input       wr,
    input       ok,         // memory data ready (reads) or write done
    input       drop,       // the core ignored an enable (jtz8000_core cdrop)
    output      cen,
    output reg  ovf,        // sticky: a lost enable could not be recorded
    output reg  stl         // sticky: the memory was late at least once (a stall)
);

reg  [MW-1:0] miss;
reg  [   2:0] pcnt;         // clocks since the last nominal enable
reg           nom, cen_l, fast;
wire          stall, replay, full;

assign stall  = bcap & (rd | wr) & ~ok;
assign replay = ~nom & ~cen_in & ~cen_l & miss!=0;
assign cen    = ~stall & (nom | replay);
assign full   = &miss;

always @(posedge clk) begin
    if( rst ) begin
        nom   <= 0;
        cen_l <= 0;
        pcnt  <= 0;
        fast  <= 0;
    end else begin
        nom   <= cen_in;    // nominal enable, one clock late
        cen_l <= cen;
        if( nom ) begin
            pcnt <= 1;
            fast <= pcnt!=0 && pcnt<4;
        end else if( pcnt!=7 && pcnt!=0 ) begin
            pcnt <= pcnt + 1'd1;
        end
    end
end

always @(posedge clk) begin
    if( rst ) begin
        miss <= 0;
        ovf  <= 0;
        stl  <= 0;
    end else begin
        if( nom && stall ) stl <= 1;
        if( nom && stall ) begin
            if( full || fast ) ovf <= 1; else miss <= miss + 1'd1;
        end
        if( drop ) ovf <= 1;
        if( replay && !stall ) miss <= miss - 1'd1;
    end
end

`ifdef SIMULATION
reg ovf_l;
always @(posedge clk) begin
    ovf_l <= rst ? 1'b0 : ovf;
    if( ovf && !ovf_l ) $display("ERROR: %m lost CPU time (memory latency or enables too close)");
end
`endif

endmodule
