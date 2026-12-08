module test;

localparam integer N    = 24,
           PER  = 32*4*14*20,
           A1   = 17'h0100,
           A2   = 17'h0300,
           IDLE = -10;

reg         clk=0, rst=1, dacs=0, wr_n=1;
reg  [ 3:0] addr=0;
reg  [ 7:0] din=0;
reg  [ 3:0] cencnt=0;
reg         cen=0;
wire signed [10:0] snda;
wire [16:0] roma_addr, romb_addr;
wire        roma_cs, romb_cs;
reg  [ 7:0] roma_dout=8'hff, romb_dout=8'hff;
reg         roma_ok=0, romb_ok=0;
reg  [ 7:0] rom[0:131071];
integer     i, bad=0;

always #10 clk=~clk;

always @(posedge clk) begin
    cen    <= cencnt==13;
    cencnt <= cencnt==13 ? 4'd0 : cencnt+4'd1;
end

reg [16:0] la=0, lb=0;
reg [ 3:0] ca=0, cb=0;
always @(posedge clk) begin
    la <= roma_addr;
    lb <= romb_addr;
    if( la!=roma_addr ) begin ca<=0; roma_ok<=0; roma_dout<=8'hff; end
    else if( !roma_ok ) begin
        ca <= ca+1'd1;
        if( ca==10 ) begin roma_ok<=1; roma_dout<=rom[roma_addr]; end
    end
    if( lb!=romb_addr ) begin cb<=0; romb_ok<=0; romb_dout<=8'hff; end
    else if( !romb_ok ) begin
        cb <= cb+1'd1;
        if( cb==10 ) begin romb_ok<=1; romb_dout<=rom[romb_addr]; end
    end
end

initial begin
    for(i=0;i<131072;i=i+1) rom[i]=8'hff;
    rom[0] = 8'h36;
    for(i=0;i<N;i=i+1) begin
        rom[A1+i] = 8'h41+i;
        rom[A2+i] = 8'h20+i;
    end
    rom[A1+N] = 8'hff;
    rom[A2+N] = 8'hff;
end

task wr(input [3:0] a, input [7:0] d); begin
    addr=a; dacs=1; wr_n=1; din=d;
    repeat(2) @(posedge clk);
    wr_n=0;
    repeat(4) @(posedge clk);
    wr_n=1;
    @(posedge clk);
    dacs=0;
    repeat(20) @(posedge clk);
end endtask

task rd(input [3:0] a); begin
    addr=a; dacs=1; wr_n=1;
    repeat(6) @(posedge clk);
    dacs=0;
    repeat(20) @(posedge clk);
end endtask

task effect(input [16:0] st); begin
    wr(2, st[7:0]); wr(3, st[15:8]); wr(4, {7'd0,st[16]});
    wr(0, 8'hE0);   wr(1, 8'h0F);
    wr(12, 8'hF0);
    wr(13, 8'h01);
    t_rd = $time;
    rd(5);
end endtask

integer      n=0;
time         lt[0:4095];
integer      lv[0:4095];
always @(snda) if( !rst && n<4096 ) begin lt[n]=$time; lv[n]=snda; n=n+1; end

time t_trig, t_re, t_stop, t_rd;
integer k0, k1, k2, kk, nn, d1, d2;

task check(input ok, input [8*60-1:0] msg); begin
    if( !ok ) begin $display("FAIL: %0s", msg); bad=bad+1; end
end endtask

function integer first_after(input time t); integer j; begin
    first_after=-1;
    for(j=0;j<n && first_after<0;j=j+1) if( lt[j]>t ) first_after=j;
end endfunction

initial begin
    repeat(40) @(posedge clk);
    rst=0;
    repeat(400) @(posedge clk);
    check( snda==IDLE, "idle level is ROM[0]" );

    wr(2, A1[7:0]); wr(3, A1[15:8]); wr(4, 0);
    wr(0, 8'hE0);   wr(1, 8'h0F);
    wr(12, 8'hF0);  wr(13, 8'h01);
    t_trig = $time;
    rd(5);
    #(3*N*PER+20000);
    k0 = first_after(t_trig);
    check( k0>=0, "output changed after trigger" );
    $display("first sample %0d at +%0d ns", lv[k0], lt[k0]-t_trig);
    check( lv[k0]==1, "first sample is byte[start]" );
    check( lt[k0]-t_trig < 3000, "first sample within 3 us of the trigger" );
    for(kk=0;kk<3*N;kk=kk+1) begin
        check( lv[k0+kk]==((kk%(N+1))==N ? 63 : (kk%(N+1))+1), "sample sequence / loop" );
        if( lv[k0+kk]!=((kk%(N+1))==N ? 63 : (kk%(N+1))+1) && bad<4 ) $display("  at %0d: got %0d exp %0d",kk,lv[k0+kk],((kk%(N+1))==N ? 63 : (kk%(N+1))+1));
        if( bad>4 ) kk=3*N;
    end
    d1 = lt[k0+2*N+2]-lt[k0+N+1];
    $display("loop period %0d ns, N*step = %0d ns", d1, N*PER);
    check( d1 > N*PER-2000 && d1 < N*PER+2000, "loop is exactly N steps" );

    t_re = $time;
    effect(A2);
    #(N*PER+20000);
    k1 = first_after(t_re);
    for(kk=k1; kk<n && lv[kk]!=-32; kk=kk+1) ;
    check( kk<n, "retrigger reaches byte[new start]" );
    $display("retrigger: byte[new start] at +%0d ns after the effect task began (task itself takes ~%0d ns)", lt[kk]-t_re, t_rd-t_re);
    check( lt[kk]-t_rd < 3000, "retrigger first sample within 3 us of the read" );
    for(nn=0;nn<N+3;nn=nn+1) begin
        check( lv[kk+nn]==((nn%(N+1))==N ? 63 : (-32+(nn%(N+1)))), "retrigger sequence" );
    end

    wr(13, 8'h00);
    t_stop = $time;
    repeat(2*N*PER/20) @(posedge clk);
    check( snda==IDLE, "idle level after stop is ROM[0]" );
    nn=0;
    for(kk=0;kk<n;kk=kk+1) if( lv[kk]==63 ) nn=nn+1;
    check( nn>=3, "marker byte output once per loop" );

    t_trig = $time;
    effect(A1);
    #(2*PER+20000);
    k2 = first_after(t_trig);
    for(kk=k2; kk<n && lv[kk]!=1; kk=kk+1) ;
    check( kk<n, "restart after stop" );

    if( bad==0 ) $display("PASS"); else $display("FAIL (%0d)", bad);
    $finish;
end

jt007232 #(.NOGAIN(1)) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .addr       ( addr      ),
    .dacs       ( dacs      ),
    .wr_n       ( wr_n      ),
    .din        ( din       ),
    .cen_q      (           ),
    .cen_e      (           ),
    .swap_gains ( 1'b0      ),
    .roma_addr  ( roma_addr ),
    .roma_dout  ( roma_dout ),
    .roma_cs    ( roma_cs   ),
    .roma_ok    ( roma_ok   ),
    .romb_addr  ( romb_addr ),
    .romb_dout  ( romb_dout ),
    .romb_cs    ( romb_cs   ),
    .romb_ok    ( romb_ok   ),
    .snda       ( snda      ),
    .sndb       (           ),
    .snd        (           ),
    .debug_bus  ( 8'd0      ),
    .st_dout    (           )
);

endmodule
