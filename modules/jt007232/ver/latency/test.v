module test;

localparam TICK=53, MAXLAT=48, PLAYS=600;

reg         clk=0, rst=1, cen_q=0, loop=0, play=0, load=0, play_q=0,
            chk_en=0, armed=0, check_now=0, ticked=0;
reg  [ 5:0] tcnt=0;
reg  [16:0] rom_start=0;
reg  [11:0] pre0=12'hfff;
reg  [ 1:0] pre_sel=0;
reg  [ 7:0] rom[0:255];
reg  [16:0] la_f=0, la_s=0;
reg  [ 7:0] dout_f=0, dout_s=0;
reg  [ 5:0] wait_s=0;
reg         ok_f=0, ok_s=0;
wire [16:0] addr_f, addr_s;
wire signed [6:0] snd_f, snd_s;
reg  signed [6:0] snd_l=0, snd_exp=0;
integer     i, kind, bad=0, changes=0, checked=0;

always #10 clk=~clk;

always @(posedge clk) begin
    tcnt  <= tcnt==TICK-1 ? 6'd0 : tcnt+6'd1;
    cen_q <= tcnt==TICK-1;
end

always @(posedge clk) begin
    la_f <= addr_f;
    la_s <= addr_s;
    if( la_f!=addr_f ) ok_f <= 0;
    else if( !ok_f ) begin
        ok_f   <= 1;
        dout_f <= rom[addr_f[7:0]];
    end
    if( la_s!=addr_s ) begin
        ok_s   <= 0;
        dout_s <= 8'h5a;
        wait_s <= 6'($urandom_range(MAXLAT));
    end else if( !ok_s ) begin
        if( wait_s==0 ) begin
            ok_s   <= 1;
            dout_s <= rom[addr_s[7:0]];
        end else wait_s <= wait_s-6'd1;
    end
end

always @(posedge clk) if( !rst ) begin
    snd_l     <= snd_f;
    play_q    <= play;
    check_now <= 0;
    if( play && !play_q && chk_en ) begin
        armed   <= 1;
        ticked  <= cen_q;
        snd_exp <= 7'(rom[rom_start[7:0]][6:0]-7'h40);
    end else if( armed && cen_q ) begin
        if( ticked ) begin
            armed     <= 0;
            check_now <= 1;
        end
        ticked <= 1;
    end
    if( check_now ) begin
        if( snd_f!==snd_exp ) begin
            if( bad<5 ) $display("first sample at %0t: %0d, expected %0d", $time, snd_f, snd_exp);
            bad <= bad+1;
        end
        checked <= checked+1;
    end
    if( snd_f!==snd_s ) begin
        if( bad<5 ) $display("mismatch at %0t: %0d <> %0d", $time, snd_f, snd_s);
        bad <= bad+1;
    end
    if( snd_f!=snd_l ) changes <= changes+1;
end

initial begin
    for( i=0; i<256; i=i+1 ) rom[i] = 8'($urandom_range(127));
    for( i=8; i<256; i=i+23 ) rom[i] = 8'h80 | rom[i];
    repeat(20) @(negedge clk);
    rst = 0;
    for( i=0; i<PLAYS; i=i+1 ) begin
        if( $urandom_range(7)==0 ) repeat(3000+$urandom_range(3000)) @(negedge clk);
        else repeat($urandom_range(400)) @(negedge clk);
        rom_start = 17'($urandom_range(250));
        loop      = 1'($urandom_range(1));
        pre_sel   = 2'($urandom_range(3));
        pre0      = 12'hfff-12'($urandom_range(5));
        load      = 1;
        @(negedge clk);
        load      = 0;
        repeat(150+$urandom_range(TICK)) @(negedge clk);
        kind   = $urandom_range(3);
        chk_en = kind>=2;
        play   = 1;
        repeat( kind==0 ? 60+$urandom_range(90) : 1+$urandom_range(40) ) @(negedge clk);
        play   = 0;
        chk_en = 0;
        if( kind==1 ) begin
            repeat(2+$urandom_range(20)) @(negedge clk);
            play = 1;
            repeat(1+$urandom_range(3)) @(negedge clk);
            play = 0;
        end
        if( $urandom_range(3)==0 ) rom_start = 17'($urandom_range(250));
    end
    repeat(4*TICK) @(negedge clk);
    $display("%0d plays, %0d first samples checked, %0d output changes, %0d errors", PLAYS, checked, changes, bad);
    if( bad==0 && changes>PLAYS && checked>PLAYS/4 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jt007232_channel uut_fast(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen_q      ( cen_q     ),
    .rom_start  ( rom_start ),
    .pre0       ( pre0      ),
    .pre_sel    ( pre_sel   ),
    .loop       ( loop      ),
    .play       ( play      ),
    .load       ( load      ),
    .rom_addr   ( addr_f    ),
    .rom_cs     (           ),
    .rom_ok     ( ok_f      ),
    .rom_dout   ( dout_f    ),
    .snd        ( snd_f     )
);

jt007232_channel uut_slow(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen_q      ( cen_q     ),
    .rom_start  ( rom_start ),
    .pre0       ( pre0      ),
    .pre_sel    ( pre_sel   ),
    .loop       ( loop      ),
    .play       ( play      ),
    .load       ( load      ),
    .rom_addr   ( addr_s    ),
    .rom_cs     (           ),
    .rom_ok     ( ok_s      ),
    .rom_dout   ( dout_s    ),
    .snd        ( snd_s     )
);

endmodule
