`timescale 1ns / 1ps

module test;

localparam integer PERIOD   = 10;
localparam integer HF       = 1;
localparam integer BA0_LEN  = 64,
                   BA1_LEN  = 32,
                   BA2_LEN  = 64,
                   BA3_LEN  = 64;
localparam integer MAXA0    = 9,
                   MAXAN    = 13;
localparam integer IDLE0    = 10,
                   IDLE     = 30;
localparam integer WRCHANCE = 10;
localparam integer RFSH_PERIOD = 512;
`ifdef SIM_TIME
localparam integer SIM_TIME = `SIM_TIME;
`else
localparam integer SIM_TIME = 500_000;
`endif

reg         rst, clk, clk_sdram;
wire        init, rq_rst;
wire [21:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr;
wire [ 3:0] rd, wr, rdy, ack, dok;
wire [ 3:0] bad;
wire [ 3:0] idle_cmd;
wire [15:0] ba0_din, dout;
wire [ 1:0] ba0_dsn;
wire [31:0] rd_cnt0, rd_cnt1, rd_cnt2, rd_cnt3;

wire [15:0] sdram_dq;
wire [12:0] sdram_a;
wire [ 1:0] sdram_dqm, sdram_ba;
wire        sdram_nwe, sdram_ncas, sdram_nras, sdram_ncs, sdram_cke;

reg         rfsh, help_l, row_wait;
integer     rfsh_cnt, help_cnt, seed_skip, dummy;

assign wr[3:1] = 0;
assign rq_rst  = rst | init;
assign idle_cmd = { uut.u_bank3.idle, uut.u_bank2.idle, uut.u_bank1.idle, uut.u_bank0.idle } &
                  { uut.bx3_cmd!=4'b0111, uut.bx2_cmd!=4'b0111, uut.bx1_cmd!=4'b0111, uut.bx0_cmd!=4'b0111 };

always @(posedge clk) begin
    if( rst ) begin
        rfsh_cnt <= 0;
        rfsh     <= 0;
        help_l   <= 0;
        help_cnt <= 0;
        row_wait <= 0;
    end else begin
        rfsh_cnt <= rfsh_cnt==RFSH_PERIOD-1 ? 0 : rfsh_cnt+1;
        rfsh     <= rfsh_cnt==0;
        help_l   <= uut.help;
        if( uut.help && !help_l ) help_cnt <= help_cnt+1;
        if( !init && uut.u_bank1.st[uut.u_bank1.PRE_ACT] && !uut.bg[1] ) begin
            row_wait <= 1;
            if( uut.bx1_a !== uut.ba1_addr_l[21:9] || uut.bx1_cmd !== 4'b0111 ) begin
                $display("FAIL: bank 1 must present the row and wait for its grant");
                $finish;
            end
        end
    end
end

ba_requester #(.BANK(0),.DW(BA0_LEN),.RW(1),.IDLE(IDLE0),.WRCHANCE(WRCHANCE),.MAXA(MAXA0)) u_ba0(
    .rst        ( rq_rst        ),
    .clk        ( clk           ),
    .ba_addr    ( ba0_addr      ),
    .ba_rd      ( rd[0]         ),
    .ba_wr      ( wr[0]         ),
    .ba_dout    ( ba0_din       ),
    .ba_dout_m  ( ba0_dsn       ),
    .ba_rdy     ( rdy[0]        ),
    .ba_ack     ( ack[0]        ),
    .ba_dok     ( dok[0]        ),
    .sdram_dq   ( dout          ),
    .rd_cnt     ( rd_cnt0       ),
    .bad        ( bad[0]        )
);

ba_requester #(.BANK(1),.DW(BA1_LEN),.RW(0),.IDLE(IDLE),.WRCHANCE(0),.MAXA(MAXAN)) u_ba1(
    .rst        ( rq_rst        ),
    .clk        ( clk           ),
    .ba_addr    ( ba1_addr      ),
    .ba_rd      ( rd[1]         ),
    .ba_wr      (               ),
    .ba_dout    (               ),
    .ba_dout_m  (               ),
    .ba_rdy     ( rdy[1]        ),
    .ba_ack     ( ack[1]        ),
    .ba_dok     ( dok[1]        ),
    .sdram_dq   ( dout          ),
    .rd_cnt     ( rd_cnt1       ),
    .bad        ( bad[1]        )
);

ba_requester #(.BANK(2),.DW(BA2_LEN),.RW(0),.IDLE(IDLE),.WRCHANCE(0),.MAXA(MAXAN)) u_ba2(
    .rst        ( rq_rst        ),
    .clk        ( clk           ),
    .ba_addr    ( ba2_addr      ),
    .ba_rd      ( rd[2]         ),
    .ba_wr      (               ),
    .ba_dout    (               ),
    .ba_dout_m  (               ),
    .ba_rdy     ( rdy[2]        ),
    .ba_ack     ( ack[2]        ),
    .ba_dok     ( dok[2]        ),
    .sdram_dq   ( dout          ),
    .rd_cnt     ( rd_cnt2       ),
    .bad        ( bad[2]        )
);

ba_requester #(.BANK(3),.DW(BA3_LEN),.RW(0),.IDLE(IDLE),.WRCHANCE(0),.MAXA(MAXAN)) u_ba3(
    .rst        ( rq_rst        ),
    .clk        ( clk           ),
    .ba_addr    ( ba3_addr      ),
    .ba_rd      ( rd[3]         ),
    .ba_wr      (               ),
    .ba_dout    (               ),
    .ba_dout_m  (               ),
    .ba_rdy     ( rdy[3]        ),
    .ba_ack     ( ack[3]        ),
    .ba_dok     ( dok[3]        ),
    .sdram_dq   ( dout          ),
    .rd_cnt     ( rd_cnt3       ),
    .bad        ( bad[3]        )
);

jtframe_sdram64 #(
    .AW     ( 22      ),
    .HF     ( HF      ),
    .BA0_LEN( BA0_LEN ),
    .BA1_LEN( BA1_LEN ),
    .BA2_LEN( BA2_LEN ),
    .BA3_LEN( BA3_LEN )
) uut(
    .rst        ( rst           ),
    .clk        ( clk           ),
    .clk_dq    ( clk ),
    .init       ( init          ),
    .rfsh       ( rfsh          ),

    .ba0_addr   ( ba0_addr      ),
    .ba1_addr   ( ba1_addr      ),
    .ba2_addr   ( ba2_addr      ),
    .ba3_addr   ( ba3_addr      ),
    .rd         ( rd            ),
    .wr         ( wr            ),
    .ba0_din    ( ba0_din       ),
    .ba0_dsn    ( ba0_dsn       ),
    .ba1_din    ( 16'd0         ),
    .ba1_dsn    ( 2'd3          ),
    .ba2_din    ( 16'd0         ),
    .ba2_dsn    ( 2'd3          ),
    .ba3_din    ( 16'd0         ),
    .ba3_dsn    ( 2'd3          ),
    .rdy        ( rdy           ),
    .dok        ( dok           ),
    .ack        ( ack           ),
    .dst        (               ),

    .prog_en    ( 1'b0          ),
    .prog_addr  ( 22'd0         ),
    .prog_rd    ( 1'b0          ),
    .prog_wr    ( 1'b0          ),
    .prog_din   ( 16'd0         ),
    .prog_dsn   ( 2'd0          ),
    .prog_ba    ( 2'd0          ),
    .prog_dst   (               ),
    .prog_dok   (               ),
    .prog_rdy   (               ),
    .prog_ack   (               ),

    .sdram_dq   ( sdram_dq      ),
    .sdram_a    ( sdram_a       ),
    .sdram_dqml ( sdram_dqm[0]  ),
    .sdram_dqmh ( sdram_dqm[1]  ),
    .sdram_ba   ( sdram_ba      ),
    .sdram_nwe  ( sdram_nwe     ),
    .sdram_ncas ( sdram_ncas    ),
    .sdram_nras ( sdram_nras    ),
    .sdram_ncs  ( sdram_ncs     ),
    .sdram_cke  ( sdram_cke     ),
    .dout       ( dout          )
);

mt48lc16m16a2 sdram(
    .Clk        ( clk_sdram     ),
    .Cke        ( sdram_cke     ),
    .Dq         ( sdram_dq      ),
    .Addr       ( sdram_a       ),
    .Ba         ( sdram_ba      ),
    .Cs_n       ( sdram_ncs     ),
    .Ras_n      ( sdram_nras    ),
    .Cas_n      ( sdram_ncas    ),
    .We_n       ( sdram_nwe     ),
    .Dqm        ( sdram_dqm     ),
    .downloading( 1'b0          ),
    .VS         ( 1'b0          ),
    .frame_cnt  ( 0             )
);

initial begin
    clk = 0;
    clk_sdram = 0;
    forever begin
        #(PERIOD/2) clk = ~clk;
        clk_sdram = clk;
    end
end

reg [18:0] bank_out;

always @(*) begin
    case( uut.bg )
        4'b0000,
        4'b0001: bank_out = {2'd0, uut.bx0_cmd, uut.bx0_a};
        4'b0010: bank_out = {2'd1, uut.bx1_cmd, uut.bx1_a};
        4'b0100: bank_out = {2'd2, uut.bx2_cmd, uut.bx2_a};
        4'b1000: bank_out = {2'd3, uut.bx3_cmd, uut.bx3_a};
        default: bank_out = 'bx;
    endcase
end

always @(posedge clk) if( !rq_rst && !uut.rfshing && !uut.prog_en ) begin
    if( {uut.next_ba, uut.next_cmd, uut.next_a} !== bank_out ) begin
        $display("FAIL: wrong SDRAM output for grant %b at %t", uut.bg, $time);
        $finish;
    end
end

always @(posedge clk) begin
    if( |bad ) begin
        $display("FAIL: wrong data read (bank flags %b) at %t", bad, $time);
        $finish;
    end
    if( !rq_rst && uut.help && |idle_cmd ) begin
        $display("FAIL: command from IDLE while help is set (bank flags %b) at %t", idle_cmd, $time);
        $finish;
    end
end

initial begin
    if( $value$plusargs("SEED_SKIP=%d", seed_skip) ) repeat(seed_skip) dummy = $random;
    rst = 1;
    #100 rst = 0;
    #SIM_TIME;
    $display("Reads checked per bank: %0d %0d %0d %0d", rd_cnt0, rd_cnt1, rd_cnt2, rd_cnt3);
    $display("Refresh help periods: %0d", help_cnt);
    if( !row_wait ) begin
        $display("FAIL: bank 1 never waited for an ACTIVE grant");
    end else if( help_cnt==0 ) begin
        $display("FAIL: refresh help never started, the test did not reach the case it checks");
    end else begin
        $display("PASS");
    end
    $finish;
end

endmodule

module ba_requester #(parameter
    BANK=0, DW=64, RW=0, IDLE=50, WRCHANCE=5, MAXA=11
)(
    input               rst,
    input               clk,
    output reg [21:0]   ba_addr,
    output reg          ba_rd,
    output reg          ba_wr,
    output reg [15:0]   ba_dout,
    output reg [ 1:0]   ba_dout_m,
    input               ba_rdy,
    input               ba_ack,
    input               ba_dok,
    input      [15:0]   sdram_dq,
    output reg [31:0]   rd_cnt,
    output reg          bad
);

localparam STALL_LIMIT = 8000;
localparam WORDS = 1<<(MAXA+1);

reg  [15:0] mem_data[0:WORDS-1];
reg  [DW-1:0] data_read;
reg         waiting, rd_cycle;
integer     stall, file, fcnt;

wire [DW-1:0] expected = DW==64 ? { mem_data[ba_addr[MAXA:0]+3], mem_data[ba_addr[MAXA:0]+2],
                                    mem_data[ba_addr[MAXA:0]+1], mem_data[ba_addr[MAXA:0]] } :
                         DW==32 ? { mem_data[ba_addr[MAXA:0]+1], mem_data[ba_addr[MAXA:0]] } :
                                    mem_data[ba_addr[MAXA:0]];
wire [15:0]   expected_low = mem_data[ba_addr[MAXA:0]];
wire [15:0]   wr_masked = { ba_dout_m[1] ? expected_low[15:8] : ba_dout[15:8],
                            ba_dout_m[0] ? expected_low[ 7:0] : ba_dout[ 7:0] };
wire [DW-1:0] next_data = DW==16 ? sdram_dq : { sdram_dq, data_read[DW-1:(DW>16?16:0)] };

initial begin
    file = $fopen($sformatf("sdram_bank%0d.bin",BANK),"rb");
    if( file==0 ) begin
        $display("FAIL: cannot open sdram_bank%0d.bin", BANK);
        $finish;
    end
    fcnt = $fread(mem_data, file);
    $fclose(file);
end

always @(posedge clk) begin
    if( rst ) begin
        ba_addr  <= 0;
        ba_rd    <= 0;
        ba_wr    <= 0;
        ba_dout  <= 0;
        ba_dout_m<= 0;
        waiting  <= 0;
        rd_cycle <= 0;
        stall    <= 0;
        rd_cnt   <= 0;
        bad      <= 0;
    end else begin
        if( ba_dok ) data_read <= next_data;
        if( ba_rdy && rd_cycle ) begin
            rd_cnt <= rd_cnt+1;
            if( next_data !== expected ) begin
                $display("Bank %0d read %X at address %X, expected %X", BANK, next_data, ba_addr, expected);
                bad <= 1;
            end
        end
        if( !waiting || ba_rdy ) begin
            if( $random%100 >= IDLE ) begin
                if( DW==64 )      ba_addr[MAXA:2] <= $random;
                else if( DW==32 ) ba_addr[MAXA:1] <= $random;
                else              ba_addr[MAXA:0] <= $random;
                if( RW && $random%100 > (100-WRCHANCE) ) begin
                    ba_rd     <= 0;
                    ba_wr     <= 1;
                    ba_dout   <= $random;
                    ba_dout_m <= $random;
                    rd_cycle  <= 0;
                end else begin
                    ba_rd     <= 1;
                    ba_wr     <= 0;
                    rd_cycle  <= 1;
                end
                waiting <= 1;
                stall   <= 0;
            end else begin
                rd_cycle <= 0;
                waiting  <= 0;
            end
        end else begin
            stall <= stall+1;
            if( stall==STALL_LIMIT ) begin
                $display("FAIL: bank %0d stalled at %t", BANK, $time);
                $finish;
            end
            if( ba_ack ) begin
                if( ba_wr ) mem_data[ba_addr[MAXA:0]] <= wr_masked;
                ba_rd <= 0;
                ba_wr <= 0;
            end
        end
    end
end

endmodule
