// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub Rev 4: two W9825G6KH-6 devices share the command and data buses.
// Uses the jtframe_sdram64 interface expected by jtframe_board_sdram.
module jtframe_gamebub_sdram_interleave #(
    parameter AW=22, HF=0, SHIFTED=!HF, MISTER=0,
    parameter BA0_LEN=32, BA1_LEN=32, BA2_LEN=32, BA3_LEN=32, PROG_LEN=32,
    parameter BA0_WEN=1, BA1_WEN=0, BA2_WEN=0, BA3_WEN=0,
    parameter BA0_AUTOPRECH=0, BA1_AUTOPRECH=0, BA2_AUTOPRECH=0, BA3_AUTOPRECH=0
)(
    input  wire rst, clk, clk_dq, rfsh,
    output wire init,
    input  wire [AW-1:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr,
    input  wire [3:0] rd, wr,
    input  wire [15:0] ba0_din, ba1_din, ba2_din, ba3_din,
    input  wire [1:0] ba0_dsn, ba1_dsn, ba2_dsn, ba3_dsn,
    output wire [3:0] ack, dst, rdy, dok,
    output reg  [15:0] dout,

    input  wire prog_en, prog_rd, prog_wr,
    input  wire [AW-1:0] prog_addr,
    input  wire [1:0] prog_ba, prog_dsn,
    input  wire [15:0] prog_din,
    output reg  prog_ack,
    output wire prog_dst, prog_rdy, prog_dok,

    inout  wire [15:0] sdram_dq,
`ifdef VERILATOR
    output wire [15:0] sdram_din,
`endif
    output reg  [12:0] sdram_a,
    output reg  [1:0] sdram_ba, sdram_ncs,
    output reg  sdram_nras, sdram_ncas, sdram_nwe, sdram_dqml, sdram_dqmh,
    output wire sdram_cke
);

// W9825G6KH-6, CAS 2. Convert minimum times to whole clocks at elaboration.
// The 200 us power-up delay needs a 64-bit intermediate product.
function automatic [14:0] clocks(input longint unsigned ns);
    clocks = 15'((ns * `JTFRAME_MCLK + 999_999_999) / 1_000_000_000);
endfunction
localparam [14:0] POWER_CYCLES = clocks(200_000);
localparam [3:0] TRP=4'(clocks(15)), TRCD=4'(clocks(15)), TWR=2;
localparam [3:0] TRAS=4'(clocks(42)), TRC=4'(clocks(60));
// Even the earliest PRE followed by ACT must respect the full row cycle.
localparam [3:0] MIN_OPEN = TRAS+TRP < TRC ? TRC-TRP : TRAS;

// Both chips serve 32-bit programming reads. Each uses the longest
// read needed by its own pair of banks, in 16-bit SDRAM words.
localparam [3:0] BL0 = BA0_LEN==64 || BA1_LEN==64 || PROG_LEN==64 ? 4 : 2;
localparam [3:0] BL1 = BA2_LEN==64 || BA3_LEN==64 || PROG_LEN==64 ? 4 : 2;
localparam [2:0] MRS=0, REF=1, PRE=2, ACT=3, WR=4, RD=5, NOP=7;
localparam [3:0] WRITABLE = {BA3_WEN[0], BA2_WEN[0], BA1_WEN[0], BA0_WEN[0]};
localparam [3:0] AUTO = {BA3_AUTOPRECH[0], BA2_AUTOPRECH[0],
                         BA1_AUTOPRECH[0], BA0_AUTOPRECH[0]};

// Both download and gameplay use the same word address translation.
// Logical bank {chip,group} owns two 8 MiB banks on that chip. Alternate
// them every 512 words so adjacent 1 KiB pages can stay open together.
wire [AW-1:0] address [0:3];
wire [15:0] data [0:3];
wire [1:0] mask [0:3];
assign {address[3],address[2],address[1],address[0]} = {ba3_addr,ba2_addr,ba1_addr,ba0_addr};
assign {data[3],data[2],data[1],data[0]} = {ba3_din,ba2_din,ba1_din,ba0_din};
assign {mask[3],mask[2],mask[1],mask[0]} = {ba3_dsn,ba2_dsn,ba1_dsn,ba0_dsn};

reg [7:0] active;
reg [12:0] row [0:7];
reg [3:0] delay_bank [0:7];
reg [2:0] min_open [0:7];
reg [1:0] last_act;
reg [3:0] read_wait, write_wait;
reg last_chip;
wire [3:0] write_req = wr & WRITABLE;
wire prog_issued;
wire prog_request = (prog_rd || prog_wr) && !prog_ack && !prog_issued;
wire [3:0] requests = prog_en ? ({4{prog_request}} & (4'b1 << prog_ba))
                              : (rd | write_req) & ~ack;
wire [3:0] auto_close = AUTO | {4{prog_en}};
wire [22:0] word_addr [0:3];
wire [2:0] op [0:3];
wire [3:0] row_request, data_request, bus_ready;

// Prepare a pending row while another bank transfers data. Each chip has
// its own tRRD restriction. DQ reservations cover the entire physical burst,
// including unused beats of a shorter logical request and bus turnaround.
for (genvar n=0; n<4; n=n+1) begin : lane
    assign word_addr[n] = {{(23-AW){1'b0}}, prog_en ? prog_addr : address[n]};
    wire [2:0] slot = {n[1:0],word_addr[n][9]};
    // Compare both row registers in parallel. Bit 9 selects the result
    // without putting a RAM lookup ahead of the comparison at 96 MHz.
    wire hit_even = active[2*n]   && row[2*n]   == word_addr[n][22:10];
    wire hit_odd  = active[2*n+1] && row[2*n+1] == word_addr[n][22:10];
    wire hit = word_addr[n][9] ? hit_odd : hit_even;
    wire writing = prog_en ? prog_wr : write_req[n];
    assign op[n] = !active[slot] ? ACT : !hit ? PRE : writing ? WR : RD;
    wire pending = requests[n] && delay_bank[slot]==0;
    // With single writes, the device may begin auto-precharge on the
    // next clock. Respect tRAS before allowing that internal transition.
    assign row_request[n] = pending && !hit &&
                            (active[slot] ? min_open[slot]==0 : !last_act[n[1]]);
    assign data_request[n] = pending && hit && (!auto_close[n] || min_open[slot]<=1);
    // Allow consecutive bursts on one chip. Leave a high-impedance
    // cycle when the next burst will be driven by the other chip.
    assign bus_ready[n] = writing ? write_wait==0 :
                          read_wait==0 || (read_wait==1 && last_chip==n[1]);
end

// Match JTFRAME's fixed BA0 > BA1 > BA2 > BA3 priority. Reserve the
// next data slot before checking DQ turnaround so lower-priority reads
// cannot postpone a write. PRE and ACT can still use the intervening clocks.
wire [3:0] data_grant = data_request & {~|data_request[2:0], ~|data_request[1:0],
                                        ~data_request[0], 1'b1};
wire [3:0] ready = row_request | (data_grant & bus_ready);
wire [1:0] lane_id = ready[0] ? 2'd0 : ready[1] ? 2'd1 : ready[2] ? 2'd2 : 2'd3;
wire [22:0] addr = word_addr[lane_id];
wire [2:0] selected = {lane_id,addr[9]};
wire [1:0] bank = selected[1:0];
wire ap = auto_close[lane_id];

// At power-up hold CKE and DQM high for >=200 us, precharge both devices,
// refresh eight times and program each chip. In operation return to RUN
// after every REF so a request never waits for a full batch of nine.
typedef enum logic [2:0] {POWER, PRE_ALL, REFRESH, MODE0, MODE1, RUN} state_t;
state_t state;
// Keep the command bus idle even if the clock starts before reset.
reg [14:0] timer = POWER_CYCLES;
reg [4:0] remaining;
reg [5:0] deferred;
reg starting = 1;
assign init = starting;
wire force_refresh = &deferred;
wire issuing = state==RUN && !starting && timer==0 && !force_refresh && |ready;
wire [7:0] bank_busy;
for (genvar i=0; i<8; i=i+1) begin : refresh_guard
    // Include in-flight bursts, auto-precharge, write recovery and tRAS.
    assign bank_busy[i] = delay_bank[i]!=0 || min_open[i]!=0;
end
wire [2:0] command = issuing ? op[lane_id] :
                     timer!=0 ? NOP :
                     state==PRE_ALL ? PRE :
                     state==REFRESH ? REF :
                     state==MODE0 || state==MODE1 ? MRS : NOP;
wire chip = issuing ? selected[2] : state==MODE1;
wire [3:0] burst_len = chip ? BL1 : BL0;
wire [12:0] mode = burst_len==4 ? 13'h222 : 13'h221; // single writes, CL2

// An LVBL edge can add a second batch while the first is in progress.
// Prefer idle slots, but stop granting traffic after 63 deferred clocks.
wire refresh_sent = state==REFRESH && timer==0;
always @(posedge clk) begin
    if (rst) remaining <= 8;
    else remaining <= remaining + (rfsh && !starting ? 5'd9 : 5'd0) - {4'd0,refresh_sent};

    if (rst || state!=RUN || remaining==0 || timer!=0) deferred <= 0;
    else if (!force_refresh) deferred <= deferred + 1'b1;
end

always @(posedge clk) begin
    if (rst) begin
        starting <= 1;
        state <= POWER;
        timer <= POWER_CYCLES;
    end else if (timer!=0) begin
        timer <= timer - 1'b1;
    end else case (state)
        POWER: state <= PRE_ALL;
        RUN: begin
            starting <= 0;
            if (remaining!=0 && !(|bank_busy) && (force_refresh || !(|requests))) begin
                if (|active) state <= PRE_ALL;
                else state <= REFRESH;
            end
        end
        PRE_ALL: begin
            timer <= {11'd0,TRP}-1'b1;
            state <= REFRESH;
        end
        REFRESH: begin
            timer <= {11'd0,TRC}-1'b1;
            if (!starting) state <= RUN;
            else if (remaining==1) state <= MODE0;
        end
        MODE0, MODE1: begin
            timer <= 1; // tRSC = 2 clocks including MRS
            if (state==MODE0) state <= MODE1;
            else state <= RUN;
        end
        default: state <= POWER;
    endcase
end

always @(posedge clk) begin
    if (rst || (command==PRE && !issuing)) begin
        active <= 0;
        last_act <= 0;
        read_wait <= 0;
        write_wait <= 0;
        last_chip <= 0;
        for (integer i=0; i<8; i=i+1) begin
            delay_bank[i] <= 0;
            min_open[i] <= 0;
        end
    end else begin
        last_act <= 0;
        if (read_wait!=0) read_wait <= read_wait-1'b1;
        if (write_wait!=0) write_wait <= write_wait-1'b1;
        for (integer i=0; i<8; i=i+1) begin
            if (delay_bank[i]!=0) delay_bank[i] <= delay_bank[i]-1'b1;
            if (min_open[i]!=0) min_open[i] <= min_open[i]-1'b1;
            // A closed bank has no valid row. Track its lane's address until
            // ACT sets active on the same edge that captures the row.
            if (!active[i]) row[i] <= word_addr[i/2][22:10];
        end
        if (issuing) begin
            case (command)
                ACT: begin
                    active[selected] <= 1;
                    last_act <= 2'b01 << chip;
                    delay_bank[selected] <= TRCD-1;
                    min_open[selected] <= MIN_OPEN[2:0]-1'b1;
                end
                PRE: begin
                    active[selected] <= 0;
                    delay_bank[selected] <= TRP-1;
                end
                RD, WR: begin
                    active[selected] <= !ap;
                    last_chip <= chip;
                    if (command==RD) begin
                        read_wait <= burst_len;
                        write_wait <= burst_len+3;
                        delay_bank[selected] <= burst_len + (ap ? TRP+1 : 0);
                    end else begin
                        read_wait <= 2;
                        write_wait <= 1;
                        delay_bank[selected] <= ap ? TWR+TRP-1'b1 : TWR-1'b1;
                    end
                end
                default: ;
            endcase
        end
    end
end

// Register CS, command, address, byte mask, data and drive enable together.
reg [15:0] dq_out;
reg dq_oe;
assign sdram_cke = 1'b1;
`ifdef VERILATOR
assign sdram_din = dq_out;
`else
assign sdram_dq = dq_oe ? dq_out : 16'hzzzz;
`endif
always @(posedge clk_dq) dout <= sdram_dq;
always @(posedge clk) begin
    {sdram_nras,sdram_ncas,sdram_nwe} <= rst ? NOP : command;
    sdram_ncs <= !rst && (issuing || command==MRS) ? {~chip,chip} : 2'b00;
    sdram_ba <= issuing ? bank : 2'b00;
    sdram_a <= command==ACT ? addr[22:10] :
               command==MRS ? mode :
               command==PRE ? {2'd0,!issuing,10'd0} :
                              {2'd0,ap,1'b0,addr[8:0]};
    {sdram_dqmh,sdram_dqml} <= rst || starting ? 2'b11 :
                               command==WR ? (prog_en ? prog_dsn : mask[lane_id]) : 2'b00;
    dq_oe <= !rst && command==WR;
    dq_out <= prog_en ? prog_din : data[lane_id];
end

// ACK releases the request. DST marks the first sampled word, RDY the
// last one and DOK covers all valid read words, as in jtframe_sdram64.
localparam integer LAT = SHIFTED==1 ? 2 : 3;
wire [4:0] owner = prog_en ? 5'b10000 : (5'b00001 << lane_id);
reg [4:0] reads [0:LAT+3];
reg [4:0] writes, write_done;
assign ack = reads[0][3:0] | writes[3:0];
assign prog_issued = reads[0][4] | writes[4];
always @(posedge clk) begin
    reads[0] <= !rst && command==RD ? owner : 0;
    for (integer i=1; i<=LAT+3; i=i+1) reads[i] <= rst ? 0 : reads[i-1];
    writes <= !rst && command==WR ? owner : 0;
    write_done <= rst ? 0 : writes;
    prog_ack <= !rst && prog_issued;
end
assign {prog_dst,dst} = reads[LAT] | write_done;
assign {prog_rdy,rdy} = {reads[LAT+PROG_LEN/16-1][4],
                         reads[LAT+BA3_LEN/16-1][3], reads[LAT+BA2_LEN/16-1][2],
                         reads[LAT+BA1_LEN/16-1][1], reads[LAT+BA0_LEN/16-1][0]} | write_done;
reg [4:0] reading;
assign {prog_dok,dok} = reading | reads[LAT];
always @(posedge clk) reading <= rst ? 0 : (reading | reads[LAT]) & ~{prog_rdy,rdy};
endmodule
