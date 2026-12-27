`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam [31:0] BASE  = 32'h3F00_0000;
localparam [31:0] VBASE = 32'h3FE0_0000;
localparam RING_AW = 8;
localparam RING    = 1<<RING_AW;
localparam P       = 7;
localparam [15:0] AUD_CTRL=16'h93, AUD_STATUS=16'h95;

reg clk=0, rst=1;
always #5 clk = ~clk;

// ---------------------------------------------------------------- stimulus
integer cyc=0, frame=0, nsamples=0;
reg  snd_peak=0;
reg  sample=0, cab_frame_start=0, ddr_ok=1;
reg  [2:0] cab_state=1;
reg [15:0] snd_l=0, snd_r=0;
reg [14:0] tb_tag=0;
reg        finish=0, tb_done_l=0;
reg [47:0] exp_rec[0:65535];
integer    samp_cnt=0;
reg        sample_l=0;

function [15:0] wave_l(input integer n); wave_l = n*16'd977 ^ 16'h5a5a; endfunction
function [15:0] wave_r(input integer n); wave_r = 16'h8000 - n*16'd131; endfunction

always @(posedge clk) begin
    cyc <= cyc+1;
    sample <= (cyc%P)==0;
    if((cyc%P)==1) begin
        snd_l <= wave_l(samp_cnt);
        snd_r <= wave_r(samp_cnt);
        samp_cnt <= samp_cnt+1;
    end
    cab_frame_start <= 0;
    if(cab_state==2 && finish && cyc%P==0) begin
        cab_state <= 3;
    end else if(cyc%1500==700 && cab_state==2) begin
        cab_frame_start <= 1;
        frame <= frame+1;
    end
end

always @(posedge clk) begin
    sample_l <= sample;
    tb_done_l <= cab_state==3;
    if(cab_frame_start) tb_tag <= frame[14:0];
    if(cab_state==3 && !tb_done_l) tb_tag <= tb_tag+1'd1;
    if(cab_state==1) tb_tag <= 0;
    if(sample && !sample_l) begin
        exp_rec[nsamples[15:0]] <= {snd_l, snd_r, tb_tag};
        nsamples <= nsamples+1;
    end
end

// ---------------------------------------------------------------- video writer model
reg         vburst=0, vpend=0;
reg  [ 4:0] vbeat=0;
reg  [15:0] vblock=0;
wire        vcap_busy;
integer     vbursts=0, vwords=0;
wire [28:0] vaddr = VBASE[31:3] + {vblock[9:0], 5'd0};
reg         video_on=1;

always @(posedge clk) begin
    if(!vburst && !vpend && video_on && ($urandom%60)==0) vpend <= 1;
    if(vpend && !vburst) begin vburst <= 1; vpend <= 0; vbeat <= 0; end
    if(vburst && !vcap_busy) begin
        vbeat <= vbeat+1'd1;
        if(&vbeat) begin vburst <= 0; vblock <= vblock+1'd1; end
    end
end

// ---------------------------------------------------------------- DDR model
reg  [63:0] mem[0:RING-1];
wire        ddr_sel, ddr_lock, ddr_we;
wire [ 7:0] ddr_burstcnt, ddr_be;
wire [28:0] ddr_addr;
wire [63:0] ddr_din;
reg         ddr_busy=0, hold_busy=0;
integer     stall_pct=30, beats=0, vgot=0;
reg  [28:0] waddr;

always @(posedge clk) begin
    ddr_busy <= hold_busy || ($urandom%100) < stall_pct;
    if(ddr_we && !ddr_busy) begin
        if(!ddr_sel || !ddr_lock) begin $display("write without DDR ownership"); fail(); end
        if(beats==0) begin
            waddr = ddr_addr;
            if(ddr_burstcnt!=32 || ddr_be!=8'hff || ddr_addr[4:0]!=0) begin
                $display("bad burst addr=%x cnt=%d", ddr_addr, ddr_burstcnt); fail();
            end
        end else if(ddr_addr != waddr) begin
            $display("address changed within burst"); fail();
        end
        if(waddr >= VBASE[31:3]) begin
            if(ddr_din != {35'd0, waddr} + beats) begin
                $display("video word %0d of %x corrupted: %x", beats, waddr, ddr_din); fail();
            end
            vgot = vgot+1;
        end else if(waddr >= BASE[31:3] && waddr+32 <= BASE[31:3]+RING) begin
            mem[waddr-BASE[31:3]+beats] <= ddr_din;
        end else begin
            $display("write outside the ring: %x", waddr); fail();
        end
        beats = beats==31 ? 0 : beats+1;
    end
end

// ---------------------------------------------------------------- UUT
reg         io_strobe=0, io_enable=0;
reg  [15:0] host_word=0;
wire        uio_finish, uio_bad_word, response_enable;
wire [15:0] uio_command, response_word;
wire [ 6:0] uio_words;
wire [95:0] uio_payload;
wire [159:0] aud_status;

jtframe_mister_uio transport(
    .rst                ( rst             ),
    .clk                ( clk             ),
    .io_enable          ( io_enable       ),
    .io_strobe          ( io_strobe       ),
    .host_word          ( host_word       ),
    .cab_caps           ( 128'd0          ),
    .cap_caps           ( 128'd0          ),
    .cap_result         ( 128'd0          ),
    .aud_status         ( aud_status      ),
    .cab_snapshot       ( 256'd0          ),
    .cab_snapshot_valid ( 1'b0            ),
    .response_enable    ( response_enable ),
    .response_word      ( response_word   ),
    .start              (                 ),
    .finish             ( uio_finish      ),
    .active             (                 ),
    .command            ( uio_command     ),
    .words              ( uio_words       ),
    .payload            ( uio_payload     ),
    .bad_word           ( uio_bad_word    ),
    .bad_index          (                 )
);

jtframe_mister_audcap #(.BASE(BASE),.RING_AW(RING_AW)) uut(
    .rst              ( rst                ),
    .clk              ( clk                ),
    .uio_finish       ( uio_finish         ),
    .uio_command      ( uio_command        ),
    .uio_words        ( uio_words          ),
    .uio_payload      ( uio_payload[7:0]   ),
    .uio_bad_word     ( uio_bad_word       ),
    .uio_status       ( aud_status         ),
    .cab_frame_start  ( cab_frame_start    ),
    .cab_frame_index  ( frame[14:0]-15'd1  ),
    .cab_state        ( cab_state          ),
    .sample           ( sample             ),
    .snd_peak         ( snd_peak           ),
    .snd_l            ( snd_l              ),
    .snd_r            ( snd_r              ),
    .ddr_ok           ( ddr_ok             ),
    .vcap_sel         ( vburst | vpend     ),
    .vcap_lock        ( vburst             ),
    .vcap_busy        ( vcap_busy          ),
    .vcap_burstcnt    ( 8'd32              ),
    .vcap_addr        ( vaddr              ),
    .vcap_we          ( vburst             ),
    .vcap_be          ( 8'hff              ),
    .vcap_din         ( {35'd0, vaddr} + vbeat ),
    .ddr_sel          ( ddr_sel            ),
    .ddr_lock         ( ddr_lock           ),
    .ddr_busy         ( ddr_busy           ),
    .ddr_burstcnt     ( ddr_burstcnt       ),
    .ddr_addr         ( ddr_addr           ),
    .ddr_we           ( ddr_we             ),
    .ddr_be           ( ddr_be             ),
    .ddr_din          ( ddr_din            )
);

// ---------------------------------------------------------------- Main side
reg [159:0] st;
wire        running = st[32], overrun = st[33], fault = st[34], idle = st[35];
wire [31:0] committed = st[95:64], period = st[127:96];

task word(input [15:0] w);
begin
    @(negedge clk); host_word = w; io_strobe = 1;
    @(posedge clk); #1 io_strobe = 0;
end
endtask

task begin_tx(input [15:0] cmd); begin @(negedge clk); io_enable = 1; word(cmd); end endtask
task end_tx; begin @(negedge clk); io_enable = 0; repeat(3) @(posedge clk); #1; end endtask

task read_status;
    integer i;
begin
    begin_tx(AUD_STATUS);
    for(i=0;i<10;i=i+1) begin word(0); st[i*16+:16] = response_word; end
    end_tx;
end
endtask

task ctrl(input [7:0] v, input integer n);
    integer i;
begin
    begin_tx(AUD_CTRL);
    for(i=0;i<n;i=i+1) word({8'd0, v});
    end_tx;
end
endtask

// drain state, as Main keeps it
integer base_sample;
integer rd=0, next_seq=0, first=-1, got=0, pads=0, gaps=0;

task drain(input allow_gap);
    reg [63:0] w;
    integer s, idx;
begin
    read_status;
    if(committed - rd > RING) begin $display("ring overrun in the test reader"); fail(); end
    while(rd < committed) begin
        w = mem[rd % RING];
        rd = rd+1;
        if(w==64'd0) begin
            pads = pads+1;
        end else begin
            if(pads!=0) begin $display("sample after padding"); fail(); end
            if(!w[16]) begin $display("record without valid bit: %x", w); fail(); end
            s = w[15:0];
            if(first<0) begin
                first = 0; next_seq = s;
                if(s!=0) begin $display("first seq %0d", s); fail(); end
                while(exp_rec[base_sample[15:0]] != w[63:17] && first < 8) begin
                    base_sample = base_sample+1; first = first+1;
                end
                if(first==8) begin $display("first record %x not found", w); fail(); end
            end
            if(s != next_seq[15:0]) begin
                if(!allow_gap) begin $display("seq gap: got %0d, expected %0d", s, next_seq); fail(); end
                gaps = gaps+1;
                next_seq = next_seq + ((s - next_seq) & 16'hffff);
            end
            idx = base_sample + next_seq;
            if(w[63:17] != exp_rec[idx[15:0]]) begin
                $display("record %0d: got %x expected %x", next_seq, w[63:17], exp_rec[idx[15:0]]); fail();
            end
            next_seq = next_seq+1;
            got = got+1;
        end
    end
end
endtask

task start_capture;
begin
    read_status;
    assert_msg(idle, "idle before start");
    @(posedge clk);
    base_sample = nsamples;
    ctrl(8'd1, 1);
    rd=0; next_seq=0; first=-1; got=0; pads=0; gaps=0;
    read_status;
    assert_msg(running && !overrun && !fault, "running after start");
end
endtask

integer ns_stop;

task stop_capture(input allow_gap);
begin
    ns_stop = nsamples;
    ctrl(8'd0, 1);
    read_status;
    while(!idle) begin drain(allow_gap); read_status; end
    drain(allow_gap);
    assert_msg(committed%32==0, "whole bursts");
    assert_msg(pads<32, "padding below one burst");
end
endtask

task run(input integer n, input allow_gap);
    integer k;
begin
    for(k=0;k<n;k=k+1) begin
        repeat(200) @(posedge clk);
        drain(allow_gap);
    end
end
endtask


initial begin
    repeat(10) @(posedge clk);
    rst = 0;
    repeat(10) @(posedge clk);

    read_status;
    assert_msg(st[15:0]==16'hA0D1, "magic");
    assert_msg(st[31:16]=={8'd1, 8'd8}, "version and ring size");
    assert_msg(st[63:48]==BASE[31:16], "ring base");
    assert_msg(idle && !running, "idle at reset");

    // capture across the CAB start, several frames and ring wraps
    start_capture;
    snd_peak = 1;
    run(5, 0);
    snd_peak = 0;
    read_status;
    assert_msg(st[36] && st[159:128]==0, "pre-roll ignored");
    cab_state = 2;
    wait(tb_tag!=0);
    @(negedge sample);
    snd_peak = 1;
    repeat(3) @(negedge sample);
    repeat(2) @(negedge clk);
    snd_peak = 0;
    @(negedge sample);
    run(80, 0);
    stop_capture(0);
    assert_msg(st[159:128]==4, "three held samples and a short pulse");
    assert_msg(got > 3*RING, "ring wrapped");
    assert_msg(got >= ns_stop-base_sample && got <= ns_stop-base_sample+2, "every sample recorded");
    assert_msg(period == 1024*P, "sample period");
    assert_msg(vgot > 0, "video writes went through");
    $display("case 1: %0d samples, %0d frames, %0d video words", got, frame, vgot);

    // malformed control commands change nothing
    ctrl(8'd1, 2);
    read_status; assert_msg(idle && !running, "two-byte control ignored");
    ctrl(8'h81, 0);
    read_status; assert_msg(idle && !running, "empty control ignored");

    // restart: sequence and pointer start again; no video traffic
    video_on = 0;
    start_capture;
    run(20, 0);
    stop_capture(0);
    assert_msg(st[159:128]==0, "restart clears peak counter");
    assert_msg(got > RING, "second capture");
    video_on = 1;

    // DDR stalled long enough to overflow the FIFO
    start_capture;
    run(3, 0);
    hold_busy = 1;
    repeat(1500) @(posedge clk);
    hold_busy = 0;
    run(10, 1);
    read_status;
    assert_msg(overrun, "overrun flagged");
    stop_capture(1);
    assert_msg(gaps==1, "one sequence gap after the overrun");

    // DDR becomes unusable: fault and stop
    start_capture;
    run(3, 0);
    ddr_ok = 0;
    repeat(20) @(posedge clk);
    read_status;
    assert_msg(fault && !running, "fault when DDR is not usable");
    while(!idle) begin drain(0); read_status; end
    drain(0);
    ctrl(8'd1, 1);
    read_status;
    assert_msg(fault && !running, "no start while DDR is not usable");
    ddr_ok = 1;

    // new CAB session: tags go back to zero
    cab_state = 1;
    start_capture;
    run(4, 0);
    cab_state = 2;
    run(10, 0);
    stop_capture(0);

    // the replay ends at a frame boundary without frame_start: the tag still advances
    cab_state = 1;
    start_capture;
    run(2, 0);
    cab_state = 2;
    run(6, 0);
    wait(tb_tag!=0);
    @(negedge clk);
    finish = 1;
    wait(cab_state==3);
    @(negedge clk);
    assert_msg(sample && !sample_l, "last sample at replay end");
    snd_peak=1;
    run(4, 0);
    stop_capture(0);
    assert_msg(st[159:128]==1, "last sample counted once, post-roll ignored");
    assert_msg(tb_tag==frame[14:0]+15'd1, "tag after the last interval");
    finish = 0;

    pass();
end

initial begin
    $dumpfile("test.lxt");
    $dumpvars(0,test);
    $dumpoff;
end

initial begin
    #100_000_000 $display("timeout"); fail();
end

endmodule
