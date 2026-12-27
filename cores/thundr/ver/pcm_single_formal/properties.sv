bind jtthundr_pcm_single jtthundr_pcm_single_properties u_properties(.*);

module jtthundr_pcm_single_properties(
    input clk, rst, cen, rom_cs, rom_ok, start, start_l, valid, cen_ok,
    input [2:0] st,
    input [15:0] rda,
    input [7:0] rom_data, loop,
    input signed [7:0] pcm
);

localparam IDLE=0, OS1=2, OS2=3, PLAY=4, LOOP0=5, LOOP1=6, START=7;
reg seen = 0;
wire restart = start && !start_l && valid;
wire accept = (!rom_cs || rom_ok) && cen;
wire signed [7:0] fade = pcm == -1 ? 8'sd0 : pcm >>> 1;

always @(posedge clk) begin
    if (!seen) assume(rst);
    seen <= 1;
    if (seen) begin
        if ($past(rst)) assert(st == IDLE && !rom_cs && pcm == 0);
        else if ($past(restart)) assert(st == START && !rom_cs);
        else if ($past(rom_cs && !rom_ok)) assert($stable({st,rda,pcm,loop,rom_cs}));
        else if ($past(st == PLAY && accept)) begin
            assert(rda == $past(rda) + 1'd1);
            case ($past(rom_data))
                8'hff: assert(st == IDLE && $stable(pcm));
                8'h00: assert(st == LOOP0 && $stable(pcm));
                default: assert(st == PLAY && pcm == ($past(rom_data) ^ 8'h80));
            endcase
        end else if ($past(st == LOOP0 && accept)) begin
            assert(st == LOOP1 && loop == $past(rom_data));
            assert(rda == $past(rda) + 1'd1);
        end else if ($past(st == LOOP1 && accept)) begin
            assert(pcm == $past(fade));
            assert(st == ($past(loop) <= 1 ? PLAY : LOOP1));
        end else if ($past(st == IDLE && accept)) assert(pcm == $past(fade));
        cover(st == START && $past(rom_cs && !rom_ok && !rst));
        cover(st == IDLE && $past(st == PLAY && !rst));
        cover(st == PLAY && $past(st == LOOP1 && !rst));
    end
end

endmodule
