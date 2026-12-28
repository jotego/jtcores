module retrigger(
    input clk,
    input [7:0] command,
    input initially_off
);

reg [5:0] tick = 0;
wire rst = tick < 5;
wire cen = tick % 3 == 1;
wire write = tick < 3 || (tick >= 11 && tick < 20);
wire [7:0] addr = tick == 0 ? 8'h85 : tick == 1 ? 8'h06 : 8'h86;
wire [7:0] data = tick == 0 ? 8'h11 : tick == 1 ? 8'h10 :
                  tick == 2 ? {7'd1,initially_off} : command;
wire [7:0] readback;
wire rnw = !write;

jtoutrun_pcm #(.WD(16)) u_pcm(
    .clk      ( clk      ),
    .rst      ( rst      ),
    .cen      ( cen      ),
    .cpu_cs   ( 1'b1     ),
    .cpu_addr ( addr     ),
    .cpu_dout ( data     ),
    .cpu_din  ( readback ),
    .cpu_rnw  ( rnw      ),
    .rom_data ( 8'd0     ),
    .rom_ok   ( 1'b1     ),
    .debug_bus( 8'd0     ),
    .st_dout  (          ),
    .rom_addr (          ),
    .rom_cs   (          ),
    .snd_left (          ),
    .snd_right(          ),
    .sample   (          )
);

always @(posedge clk) begin
    tick <= tick + 1'd1;
    if (tick == 36) assert(readback == $past(command,17));
end

endmodule
