/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 29-4-2021 */
/* verilator coverage_off */
module jtframe_sdram64_rfsh #(parameter HF=1, RFSHCNT=9, XL=0)
(
    input               rst,
    input               clk,

    input               start,
    output   reg        br,
    input               bg,
    input               noreq,
    output   reg        rfshing,
    output   reg        chip,
    output   reg  [3:0] cmd,
    output   reg        help,
    output              next_help,
    output              next_br,
    output       [12:0] sdram_a
);

// Frequency limits before getting a tRFC error
// HF=0 -> 60MHz  (16.67ns)
// HF=1 -> 100MHz (10ns)

localparam STW  = 3+7-(HF==1? 0 : 4),
           RFRSH= HF?2:1;

localparam CW=6;
localparam [STW-1:0] ONE=1;

//                             /CS /RAS /CAS /WE
localparam CMD_LOAD_MODE   = 4'b0___0____0____0, // 0
           CMD_REFRESH     = 4'b0___0____0____1, // 1
           CMD_PRECHARGE   = 4'b0___0____1____0, // 2
           CMD_ACTIVE      = 4'b0___0____1____1, // 3
           CMD_WRITE       = 4'b0___1____0____0, // 4
           CMD_READ        = 4'b0___1____0____1, // 5
           CMD_STOP        = 4'b0___1____1____0, // 6 Burst terminate
           CMD_NOP         = 4'b0___1____1____1, // 7
           CMD_INHIBIT     = 4'b1___0____0____0; // 8

`ifdef SIMULATION
initial begin
    if( RFSHCNT >= (1<<CW)-1 ) begin
        $display("ERROR: RFSHCNT is too large for the size of CW (%m)");
        $finish;
    end
end
`endif

assign sdram_a = 13'h400;   // used for precharging all banks

reg  [CW-1:0] cnt;
reg [STW-1:0] st;
reg           last_start;
wire   [CW:0] next_cnt;
wire          add_period = start && !last_start;
wire          completed = st[STW-1] && cnt!=0;
wire [CW-1:0] credits = help || next_cnt[CW] ? {CW{1'b1}} : next_cnt[CW-1:0];

assign next_cnt  = {1'b0, cnt} + RFSHCNT[CW-1:0];
assign next_help = next_cnt[CW:CW-1]!=0 && (next_cnt[CW] || help);
assign next_br   = !bg && ((cnt!=0 && !rfshing) || br);

always @(posedge clk) begin
    if( rst ) begin
        st      <= 1;
        cmd     <= CMD_NOP;
        cnt     <= 0;
        br      <= 0;
        rfshing <= 0;
        chip    <= 0;
        help    <= 0;
        last_start <= 0;
    end else begin
        // Forces a refresh if we have built up too much debt
        // at least half the debt must go before help is cleared
        help <= next_help;
        br   <= next_br;

        last_start <= start;
        if( add_period )
            cnt <= credits - completed;
        else if( completed )
            cnt <= cnt - 1'd1;
        if( cnt!=0 && !rfshing ) st <= 1;
        if( bg ) rfshing <= 1;
        if( rfshing || bg ) begin
            st <= { st[STW-2:0], st[STW-1] };
        end
        if( st[STW-1] ) begin
            if( cnt!=0 ) begin
                if( XL ) chip <= ~chip;
                if( !noreq ) begin
                    rfshing <= 0;
                end else  begin
                    st <= ONE << RFRSH; // do another refresh cycle as there are no requests
                end
            end else begin
                rfshing <= 0;
            end
        end
        cmd <= st[0] ? CMD_PRECHARGE : ( st[RFRSH] ? CMD_REFRESH : CMD_NOP );
    end
end

endmodule