// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub Rev 4: two W9825G6KH-6 devices share the command and data buses.
// Uses the jtframe_sdram64 interface expected by jtframe_board_sdram.
module jtframe_gamebub_sdram_mirror #(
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

// Each logical bank is one physical bank on each chip. Both devices
// must support the longest read because either one can supply any ROM.
localparam [3:0] BL = BA0_LEN==64 || BA1_LEN==64 || BA2_LEN==64 ||
                      BA3_LEN==64 || PROG_LEN==64 ? 4 : 2;
localparam [2:0] MRS=0, REF=1, PRE=2, ACT=3, WR=4, RD=5, NOP=7;
localparam [3:0] WRITABLE = {BA3_WEN[0], BA2_WEN[0], BA1_WEN[0], BA0_WEN[0]};
localparam [3:0] AUTO = {BA3_AUTOPRECH[0], BA2_AUTOPRECH[0],
                         BA1_AUTOPRECH[0], BA0_AUTOPRECH[0]};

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

// Park just one device at a time, including the drain before PRECHARGE
// ALL and the full tRFC after REF. Command slots between PRE and REF and
// during recovery remain available to the other device.
typedef enum logic [2:0] {POWER, PRE_ALL, REFRESH, MODE0, MODE1, RUN, DRAIN, RECOVER} state_t;
state_t state;
reg [14:0] timer = POWER_CYCLES;
reg starting = 1;
assign init = starting;
reg service;
wire [1:0] parked = state==RUN || starting ? 2'b00 : (2'b01 << service);
wire [7:0] busy;
for (genvar i=0; i<8; i++) begin : guard
    assign busy[i] = delay_bank[i]!=0 || min_open[i]!=0;
end
wire drained = service ? !(|busy[7:4]) : !(|busy[3:0]);
wire open_rows = service ? |active[7:4] : |active[3:0];
wire [2:0] maintenance = timer!=0 ? NOP :
                         state==PRE_ALL ? PRE :
                         state==REFRESH ? REF :
                         state==MODE0 || state==MODE1 ? MRS : NOP;

// JTFRAME queues nine refreshes per pulse. Delay the second chip by
// half a period. If LVBL inserts an early pulse, account for the previous
// pulse immediately and start the next delay without losing a batch.
localparam integer HALF_PERIOD = `JTFRAME_RFSH_M / 2;
localparam integer PHASE_W = $clog2(HALF_PERIOD+1);
reg [PHASE_W-1:0] phase;
reg [4:0] due [0:1];
reg [3:0] power_refs;
// Two chips must each complete nine commands per pulse, even at 40 MHz
// with continuous traffic (1280 clocks for 18 refreshes).
reg [4:0] deferred;
wire [1:0] batch = {phase==1 || (rfsh && phase!=0),rfsh};
wire [1:0] owed = {due[1]!=0,due[0]!=0};
always @(posedge clk) begin
    if (rst || starting) begin
        phase <= 0;
        due[0] <= 0;
        due[1] <= 0;
    end else begin
        if (rfsh) phase <= PHASE_W'(HALF_PERIOD);
        else if (phase!=0) phase <= phase-1'b1;
        for (integer c=0; c<2; c++) begin
            due[c] <= due[c] + (batch[c] ? 5'd9 : 5'd0)
                             - (maintenance==REF && service==c[0] ? 5'd1 : 5'd0);
        end
    end
    if (rst || state!=RUN || owed==0) deferred <= 0;
    else if (!(&deferred)) deferred <= deferred+1'b1;
end

always @(posedge clk) begin
    if (rst) begin
        starting <= 1;
        state <= POWER;
        timer <= POWER_CYCLES;
        power_refs <= 8;
        service <= 1;
    end else if (timer!=0) begin
        timer <= timer-1'b1;
    end else case (state)
        POWER: state <= PRE_ALL;
        PRE_ALL: begin
            timer <= {11'd0,TRP}-1'b1;
            state <= REFRESH;
        end
        REFRESH: begin
            // RECOVER itself accounts for the last tRFC clock in RUN.
            timer <= {11'd0,TRC} - (starting ? 15'd1 : 15'd2);
            if (starting) begin
                power_refs <= power_refs-1'b1;
                if (power_refs==1) state <= MODE0;
            end else state <= RECOVER;
        end
        MODE0, MODE1: begin
            timer <= 1;
            if (state==MODE0) state <= MODE1;
            else state <= RUN;
        end
        RUN: begin
            starting <= 0;
            // Do not park a chip just because a request was acknowledged.
            // Wait for the burst to finish, then go directly to PRE or REF.
            // Only forced refresh needs to stop grants and drain in flight.
            if (owed!=0 && ((requests==0 && busy==0) || &deferred)) begin
                service <= owed==3 ? !service : owed[1];
                if (&deferred) state <= DRAIN;
                else if (|active) state <= PRE_ALL;
                else state <= REFRESH;
            end
        end
        DRAIN: if (drained) begin
            if (open_rows) state <= PRE_ALL;
            else state <= REFRESH;
        end
        RECOVER: state <= RUN;
        default: state <= POWER;
    endcase
end

reg [3:0] lru;
wire can_issue = !starting && maintenance==NOP;
wire [21:0] word_addr [0:3];
wire [12:0] pin_addr [0:3];
wire [2:0] op [0:3];
wire [1:0] select_chip [0:3];
wire [3:0] row_request, data_request, bus_ready;
for (genvar n=0; n<4; n++) begin : lane
    assign word_addr[n] = prog_en ? prog_addr : address[n];
    wire ram;
    jtframe_gamebub_ram_map #(.BANK(n)) u_map(.addr(word_addr[n]), .ram(ram));
    wire writing = prog_en ? prog_wr : write_req[n];
    wire broadcast = prog_en && prog_wr && !ram;
    // Compare both address sources in parallel. Keep prog_en out of
    // the 13-bit comparisons on the request-to-command path.
    wire hit0 = active[n]   && (prog_en ? row[n]   == prog_addr[21:9] : row[n]   == address[n][21:9]);
    wire hit1 = active[n+4] && (prog_en ? row[n+4] == prog_addr[21:9] : row[n+4] == address[n][21:9]);
    // On a miss fill the empty copy first, then evict the less recently
    // read row. RAM always belongs to chip 0.
    wire prefer1 = active[n]!=active[n+4] ? active[n] : lru[n];
    wire can_use1 = !ram && !writing && !parked[1];
    wire chip = can_use1 && (parked[0] || (!hit0 && (hit1 || prefer1)));
    assign select_chip[n] = broadcast ? 2'b11 : (chip ? 2'b10 : 2'b01);

    // Check hits in parallel with chip selection. A broadcast needs both
    // copies ready for one WRITE and one ACK. PRE both on a mismatch.
    wire hit = broadcast ? hit0 && hit1 : (!parked[0] && hit0) || (can_use1 && hit1);
    wire opened = broadcast ? active[n] || active[n+4] : chip ? active[n+4] : active[n];
    wire [1:0] wait_bank = {delay_bank[n+4]!=0,delay_bank[n]!=0} | parked;
    wire [1:0] wait_pre = {min_open[n+4]!=0,min_open[n]!=0};
    wire [1:0] wait_ap = {min_open[n+4]>1,min_open[n]>1};
    wire pending = requests[n] && !(|(select_chip[n] & wait_bank));
    assign op[n] = !opened ? ACT : !hit ? PRE : writing ? WR : RD;
    assign row_request[n] = pending && !hit &&
                            !(|(select_chip[n] & (opened ? wait_pre : last_act)));
    assign data_request[n] = pending && hit &&
                             (!auto_close[n] || !(|(select_chip[n] & wait_ap)));
    assign bus_ready[n] = writing ? write_wait==0 :
                          read_wait==0 || (read_wait==1 && last_chip==chip);

    // Format each lane's address while arbitrating. PRE selects just
    // this bank (A10 low), ACT needs the row, RD/WR use the column.
    assign pin_addr[n] = can_issue && row_request[n] ?
                         (opened ? 13'd0 : word_addr[n][21:9]) :
                         {2'd0,auto_close[n],1'b0,word_addr[n][8:0]};
end

// Match JTFRAME's fixed BA0 > BA1 > BA2 > BA3 priority. Reserve the
// next data slot before checking DQ turnaround so lower-priority reads
// cannot postpone a write. PRE and ACT can still use the intervening clocks.
wire [3:0] data_grant = data_request & {~|data_request[2:0], ~|data_request[1:0],
                                        ~data_request[0], 1'b1};
wire [3:0] ready = row_request | (data_grant & bus_ready);
wire [1:0] lane_id = ready[0] ? 2'd0 : ready[1] ? 2'd1 : ready[2] ? 2'd2 : 2'd3;
wire issuing = can_issue && |ready;
wire [2:0] command = issuing ? op[lane_id] : maintenance;
wire [1:0] selected = issuing ? select_chip[lane_id] :
                      command==MRS ? (state==MODE1 ? 2'b10 : 2'b01) :
                      starting ? 2'b11 : parked;
wire [12:0] mode = BL==4 ? 13'h222 : 13'h221;

always @(posedge clk) begin
    if (rst) begin
        last_act <= 0;
        read_wait <= 0;
        write_wait <= 0;
        last_chip <= 0;
        lru <= 0;
    end else begin
        last_act <= command==ACT ? selected : 0;
        if (read_wait!=0) read_wait <= read_wait-1'b1;
        if (write_wait!=0) write_wait <= write_wait-1'b1;
        if (command==RD || command==WR) begin
            last_chip <= selected[1];
            read_wait <= command==RD ? BL : 2;
            write_wait <= command==RD ? BL+3 : 1;
            lru[lane_id] <= !selected[1];
        end
    end
end

for (genvar i=0; i<8; i++) begin : slot
    always @(posedge clk) begin
        if (rst) begin
            active[i] <= 0;
            delay_bank[i] <= 0;
            min_open[i] <= 0;
        end else begin
            if (delay_bank[i]!=0) delay_bank[i] <= delay_bank[i]-1'b1;
            if (min_open[i]!=0) min_open[i] <= min_open[i]-1'b1;
            if (!active[i]) row[i] <= word_addr[i%4][21:9];
            if (maintenance==PRE && (starting || parked[i/4])) active[i] <= 0;
            // Decode locally so the per-bank timers do not depend on
            // the command and chip multiplexers feeding the output pins.
            if (issuing && select_chip[i%4][i/4] && lane_id==i%4) begin
                case (op[i%4])
                    ACT: begin
                        active[i] <= 1;
                        delay_bank[i] <= TRCD-1;
                        min_open[i] <= MIN_OPEN[2:0]-1'b1;
                    end
                    PRE: begin
                        active[i] <= 0;
                        delay_bank[i] <= TRP-1;
                    end
                    RD, WR: begin
                        active[i] <= !auto_close[i%4];
                        if (op[i%4]==RD) delay_bank[i] <= BL + (auto_close[i%4] ? TRP+1 : 0);
                        else delay_bank[i] <= auto_close[i%4] ? TWR+TRP-1'b1 : TWR-1'b1;
                    end
                    default: ;
                endcase
            end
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
    sdram_ncs <= rst ? 2'b00 : ~selected;
    sdram_ba <= issuing ? lane_id : 2'b00;
    sdram_a <= maintenance==MRS ? mode :
               maintenance==PRE ? 13'h400 : pin_addr[lane_id];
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
