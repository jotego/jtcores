/* SPDX-License-Identifier: GPL-3.0-or-later */

module test;

localparam [28:0] BASE = 29'h07c00000;
localparam integer WORDS = 4;
localparam [31:0] SIZE32 = 12, GAME = 32'h43505331, FORMAT_VERSION = 2;
localparam [63:0] DATA = 64'h0706050403020100;

reg clk=0;
always #5 clk = ~clk;

reg rst=1, cancel=0, save_req=0, load_req=0;
reg [1:0] slot=0;
reg [31:0] game_id=GAME;
wire busy, done, rejected;
wire state_req, state_wr;
wire [15:0] state_addr;
wire [63:0] state_din;
wire [28:0] ddr_addr;
wire [63:0] ddr_din;
wire ddr_rd, ddr_we;

reg [63:0] image [0:WORDS-1];
reg [63:0] ddr [0:3][0:WORDS+2];
reg [63:0] ddr_dout=0;
reg ddr_dout_ready=0;
reg hold_read=0, hold_command=0;
integer read_delay=0, cycle=0, applied=0;
wire ddr_busy = hold_command || read_delay != 0 || cycle % 7 < 3;
wire [28:0] relative_addr = ddr_addr - BASE;
wire [1:0] ddr_slot = relative_addr[17:16];
wire [15:0] ddr_word = relative_addr[15:0];
wire state_ack = state_req && cycle % 4 == 0;
reg command_stalled = 0;
reg [94:0] stalled_command;
wire [94:0] command = {ddr_rd, ddr_we, ddr_addr, ddr_we ? ddr_din : 64'd0};

jtcps1_savestate_ddr #(.PAYLOAD_QWORDS(WORDS[15:0])) dut(
    .clk(clk), .rst(rst), .cancel(cancel),
    .save_req(save_req), .load_req(load_req), .slot(slot), .game_id(game_id),
    .busy(busy), .done(done), .rejected(rejected),
    .state_req(state_req), .state_wr(state_wr), .state_addr(state_addr),
    .state_din(state_din), .state_dout(image[state_addr]), .state_ack(state_ack),
    .ddr_addr(ddr_addr), .ddr_din(ddr_din), .ddr_rd(ddr_rd), .ddr_we(ddr_we),
    .ddr_busy(ddr_busy), .ddr_dout(ddr_dout), .ddr_dout_ready(ddr_dout_ready)
);

always @(posedge clk) begin
    cycle <= cycle + 1;
    if (command_stalled && command !== stalled_command)
        $fatal(1, "DDR command changed while waitrequest was high");
    command_stalled <= (ddr_rd || ddr_we) && ddr_busy;
    stalled_command <= command;
    ddr_dout_ready <= 0;
    if (read_delay != 0 && !hold_read) begin
        read_delay <= read_delay - 1;
        ddr_dout_ready <= read_delay == 1;
    end
    if (ddr_rd && ddr_we) $fatal(1, "Simultaneous DDR read and write");
    if ((ddr_rd || ddr_we) && !ddr_busy) begin
        if (relative_addr[28:18] != 0 || ddr_word > WORDS+2)
            $fatal(1, "DDR access outside slot image at %h", ddr_addr);
        if (ddr_rd) begin
            read_delay <= 5;
            ddr_dout <= ddr[ddr_slot][ddr_word];
        end else begin
            ddr[ddr_slot][ddr_word] <= ddr_din;
        end
    end
    if (state_ack && state_wr) begin
        image[state_addr] <= state_din;
        applied <= applied + 1;
    end
end

task automatic request(input bit load, input [1:0] requested_slot);
    begin
        @(negedge clk);
        slot = requested_slot;
        save_req = !load;
        load_req = load;
        @(negedge clk);
        save_req = 0;
        load_req = 0;
        slot = ~requested_slot;
    end
endtask

task automatic finish_request(input bit success);
    begin
        while (busy) @(negedge clk);
        if (done !== success || rejected !== !success)
            $fatal(1, "Expected success=%b, got done=%b rejected=%b", success, done, rejected);
    end
endtask

task automatic seed_image(input integer seed);
    for (integer i=0; i<WORDS; i=i+1)
        image[i] = DATA + 64'h0808080808080808 * i + seed;
endtask

task automatic check_load(input [1:0] requested_slot, input integer seed);
    integer writes_before;
    begin
        writes_before = applied;
        seed_image(999);
        request(1, requested_slot);
        finish_request(1);
        if (applied != writes_before + WORDS) $fatal(1, "Wrong restore write count");
        for (integer i=0; i<WORDS; i=i+1)
            if (image[i] !== DATA + 64'h0808080808080808 * i + seed)
                $fatal(1, "Slot %d restored wrong data at word %d", requested_slot, i);
    end
endtask

task automatic check_rejection(input [1:0] requested_slot);
    integer writes_before;
    begin
        writes_before = applied;
        request(1, requested_slot);
        finish_request(0);
        if (applied != writes_before) $fatal(1, "Rejected slot wrote to live state");
    end
endtask

initial begin
    for (integer i=0; i<4; i=i+1) begin
        ddr[i][0] = 64'h00000000ffffffff;
        for (integer word=1; word<=WORDS+2; word=word+1)
            ddr[i][word] = '0;
    end
    repeat (3) @(negedge clk);
    rst = 0;
    check_rejection(2'd0);

    for (integer i=0; i<4; i=i+1) begin
        seed_image(i);
        request(0, i[1:0]);
        if (i==1) request(1, 2'd0); // a request during a save is ignored
        finish_request(1);
        if (ddr[i][0] !== {SIZE32, 32'd0} || ddr[i][1] !== {FORMAT_VERSION, GAME})
            $fatal(1, "Wrong MiSTer header or state metadata in slot %d", i);
    end
    if (ddr[0][WORDS+2] !== 64'h6ed9817591267e8a)
        $fatal(1, "Wrong CRC-32 for bytes 0 through 31");
    for (integer i=3; i>=0; i=i-1) check_load(i[1:0], i);

    seed_image(42);
    request(0, 2'd2);
    finish_request(1);
    if (ddr[2][0] !== {SIZE32, 32'd1}) $fatal(1, "Counter did not advance");
    check_load(2'd2, 42);

    game_id = ~GAME;
    check_rejection(2'd1);
    game_id = GAME;
    ddr[1][1][63:32] = FORMAT_VERSION-1;
    check_rejection(2'd1);
    ddr[1][1][63:32] = FORMAT_VERSION;
    ddr[1][WORDS+1] = ddr[1][WORDS+1] ^ 64'd1;
    check_rejection(2'd1);

    // Interrupt an overwrite after its first payload word reached DDR.
    seed_image(83);
    request(0, 2'd2);
    while (!state_req || state_addr == 0) @(negedge clk);
    cancel = 1;
    @(negedge clk);
    cancel = 0;
    if (busy || done || ddr[2][0] !== 64'd1)
        $fatal(1, "Interrupted save exposed a partial slot or advanced its counter");
    check_rejection(2'd2);

    // Cancel a load with a DDR read outstanding and exercise the next load.
    hold_read = 1;
    hold_command = 1;
    request(1, 2'd0);
    cancel = 1;
    @(negedge clk);
    cancel = 0;
    if (!busy || !ddr_rd) $fatal(1, "Lost the stalled read during cancellation");
    hold_command = 0;
    while (read_delay == 0) @(negedge clk);
    request(1, 2'd3);
    if (!busy || state_req || ddr_rd) $fatal(1, "Did not drain the cancelled read");
    hold_read = 0;
    while (busy) @(negedge clk);
    if (done || rejected) $fatal(1, "Cancellation reported a completed request");
    check_load(2'd3, 3);

    $display("PASS");
    $finish;
end

initial begin
    #100000;
    $fatal(1, "Timed out");
end

endmodule
