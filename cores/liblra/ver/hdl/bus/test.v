/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, ready=0, tick=0;
reg [15:0] a;
reg valid, rd;
wire [13:0] cs;
reg [13:0] expected;
integer i, mode;
reg [23:0] b;
reg [1:0] ds;
reg cpu_space;
wire [15:0] din;
wire rom, ram, shared, irq;
wire [19:1] ram_a, word_addr;
wire compact, request, write, ready_word;
wire [15:0] word_out, word_in;
wire [1:0] mask_out;
reg ack_word=0;
reg [15:0] reply=0;

jtliblra_decode u_decode(
    .addr      ( a       ),
    .snd_addr  ( a       ),
    .vma       ( valid   ),
    .rnw       ( rd      ),
    .snd_vma   ( valid   ),
    .snd_rnw   ( rd      ),
    .tx_cs     ( cs[0]   ),
    .obj_cs    ( cs[1]   ),
    .share_cs  ( cs[2]   ),
    .wsg_cs    ( cs[3]   ),
    .io_cs     ( cs[6:4] ),
    .rom_cs    ( cs[7]   ),
    .irq_cs    ( cs[8]   ),
    .subrst_cs ( cs[9]   ),
    .sndrst_cs ( cs[10]  ),
    .pal_cs    ( cs[11]  ),
    .sndrom_cs ( cs[12]  ),
    .sndwsg_cs ( cs[13]  )
);

jtliblra_subbus u_sub(
    .addr       ( b[23:1]      ),
    .dsn        ( ds           ),
    .asn        ( ~valid       ),
    .rnw        ( rd           ),
    .cpu_space  ( cpu_space    ),
    .rom_data   ( 16'h1234     ),
    .ram_data   ( 16'h5678     ),
    .share_data ( 8'hef        ),
    .din        ( din          ),
    .rom_cs     ( rom          ),
    .ram_cs     ( ram          ),
    .share_cs   ( shared       ),
    .irq_cs     ( irq          ),
    .ram_addr   ( ram_a        ),
    .compact    ( compact      )
);

jtliblra_ram u_ram(
    .clk      ( clk        ),
    .rst      ( rst        ),
    .cs       ( ram        ),
    .compact  ( compact    ),
    .rnw      ( rd         ),
    .addr     ( ram_a      ),
    .dsn      ( ds         ),
    .dout     ( 16'h7654   ),
    .din      ( word_in    ),
    .ready    ( ready_word ),
    .ram_addr ( word_addr  ),
    .ram_cs   ( request    ),
    .ram_we   ( write      ),
    .ram_dsn  ( mask_out   ),
    .ram_din  ( word_out   ),
    .ram_data ( reply      ),
    .ram_ok   ( ack_word   )
);

task check_sub(input [23:0] address, input [1:0] mask, input read_cycle,
               input [3:0] selects, input [15:0] value, input packed_access);
    begin
        b = address;
        ds = mask;
        rd = read_cycle;
        #1;
        if( {rom,ram,shared,irq}!==selects || din!==value || compact!==packed_access )
            $fatal(1,"sub %h ds=%b rd=%b cs=%b din=%h packed=%b",b,ds,rd,{rom,ram,shared,irq},din,compact);
    end
endtask

reg checked=0;
initial begin
    for( mode=0; mode<4; mode=mode+1 ) begin
        {valid,rd} = mode[1:0];
        for( i=0; i<65536; i=i+1 ) begin
            a = i;
            expected = 0;
            if( valid ) begin
                expected[0]  = i<='h07ff;
                expected[1]  = i>='h0800 && i<='h1fff;
                expected[2]  = i>='h2800 && i<='h2fff;
                expected[3]  = i>='h6000 && i<='h63ff;
                expected[4]  = i>='h6800 && i<='h680f;
                expected[5]  = i>='h6810 && i<='h681f;
                expected[6]  = i>='h6820 && i<='h682f;
                expected[7]  = rd && i>='h8000;
                expected[8]  = !rd && i>='h7000 && i<='h7fff;
                expected[9]  = !rd && i>='h8000 && i<='h8fff;
                expected[10] = !rd && i>='h9000 && i<='h9fff;
                expected[11] = !rd && i>='ha000 && i<='ha001;
                expected[12] = rd && i>='he000;
                expected[13] = i<='h03ff;
            end
            #1;
            if( cs!==expected ) $fatal(1,"decode %h mode %d got %h expected %h",a,mode,cs,expected);
        end
    end
    cpu_space = 0;
    check_sub('h007ffe,0,1,8,'h1234,0);
    check_sub('h008000,0,1,0,0,0);
    check_sub('h080000,0,1,4,'h5678,0);
    if( ram_a!==0 ) $fatal(1,"work start");
    check_sub('h0bfffe,0,1,4,'h5678,0);
    if( ram_a!=='h1ffff ) $fatal(1,"work end");
    check_sub('h0c0000,0,1,0,0,0);
    check_sub('h100000,1,1,0,0,0);
    check_sub('h100ffe,2,1,2,'hef,0);
    check_sub('h101000,0,1,0,0,0);
    check_sub('h180000,0,1,4,'h5678,1);
    if( ram_a!=='h20000 ) $fatal(1,"packed start");
    check_sub('h187ffe,1,0,4,'h5678,1);
    if( word_addr!=='h27ffe || word_out!=='h0706 || mask_out!==0 || !write ) $fatal(1,"packed upper");
    check_sub('h187ffe,2,0,4,'h5678,1);
    if( word_addr!=='h27fff || word_out!=='h0504 || mask_out!==0 || !write ) $fatal(1,"packed lower");
    check_sub('h188000,0,1,0,0,0);
    check_sub('h190000,0,0,4,'h5678,0);
    if( ram_a!=='h20000 ) $fatal(1,"direct start");
    check_sub('h19fffe,1,0,4,'h5678,0);
    if( word_addr!=='h27fff || word_out!=='h7654 || mask_out!==1 ) $fatal(1,"direct pixels");
    check_sub('h1a0000,0,1,4,'h5678,0);
    if( ram_a!=='h28000 ) $fatal(1,"extra start");
    check_sub('h1dfffe,0,1,4,'h5678,0);
    if( ram_a!=='h47fff ) $fatal(1,"extra end");
    check_sub('h1e0000,0,1,0,0,0);
    check_sub('h300000,0,1,0,0,0);
    check_sub('h3ffffe,0,0,1,0,0);
    check_sub('h400000,0,0,0,0,0);
    check_sub('h190000,3,0,0,0,0);
    cpu_space = 1;
    check_sub('h100000,0,1,0,0,0);
    cpu_space = 0;
    @(negedge clk);
    check_sub('h180122,0,1,4,'h5678,1);
    repeat(5) @(negedge clk);
    reply = 16'h0a1b;
    ack_word = 1;
    #1;
    if( !request || ready_word || word_addr!=='h20122 ) $fatal(1,"first access");
    @(negedge clk);
    ack_word = 0;
    if( request || ready_word ) $fatal(1,"missing CS gap");
    repeat(4) @(negedge clk);
    if( !request || ready_word || word_addr!=='h20123 ) $fatal(1,"second access");
    reply = 16'h2c3d;
    ack_word = 1;
    #1;
    if( !ready_word || word_in!==16'habcd ) $fatal(1,"packed result");
    checked = 1;
end

reg [2:0] div=0;
wire [15:0] ma,sa;
wire [7:0] md,sd;
wire mcs,scs,tw,ow,sw,ww,ssw,srst,arst,bank;
reg run=0;
reg [1:0] start=3, coin=3;
wire flip;
reg [7:0] prog[0:255], sound[0:255], stack[0:255];
reg [7:0] mrom,srom,mem,mailbox=0;
integer writes=0, responses=0;
reg done=0;

always #5 clk=~clk;
always @(posedge clk) begin
    div <= div+1'b1;
    mrom <= prog[ma[7:0]];
    srom <= sound[sa[7:0]];
    mem <= stack[ma[7:0]];
    if( ow ) stack[ma[7:0]] <= md;
    if( ww ) mailbox <= md;
    if( ssw && sa=='h03ff && sd=='h35 ) responses <= responses+1;
    if( tw && ma=='h07ff && md=='hfa ) writes <= writes+1;
    if( sw && ma=='h2fff && md=='h5a ) done <= 1;
end

jtliblra_main u_main(
    .rst          ( rst     ),
    .clk          ( clk     ),
    .cen          ( div==0  ),
    .vblank       ( tick    ),
    .snd_tick     ( 1'b0    ),
    .addr         ( ma      ),
    .snd_addr     ( sa      ),
    .dout         ( md      ),
    .snd_dout     ( sd      ),
    .rom_cs       ( mcs     ),
    .sndrom_cs    ( scs     ),
    .rom_ok       ( ready   ),
    .snd_rom_ok   ( 1'b1    ),
    .rom_data     ( mrom    ),
    .snd_rom_data ( srom    ),
    .tx_data      ( 8'd0    ),
    .obj_data     ( mem     ),
    .share_data   ( 8'd0    ),
    .wsg_data     ( mailbox ),
    .snd_wsg_data ( mailbox ),
    .io_run       ( run     ),
    .right1       ( 5'h17   ),
    .right2       ( 5'h1e   ),
    .left1        ( 4'hb    ),
    .left2        ( 4'hd    ),
    .start        ( start   ),
    .coin         ( coin    ),
    .service      ( 1'b1    ),
    .test_mode    ( 1'b0    ),
    .cabinet      ( 1'b1    ),
    .dsw1         ( 8'h5c   ),
    .dsw2         ( 8'h38   ),
    .flip         ( flip    ),
    .tx_we        ( tw      ),
    .obj_we       ( ow      ),
    .share_we     ( sw      ),
    .wsg_we       ( ww      ),
    .snd_wsg_we   ( ssw     ),
    .sub_rst      ( srst    ),
    .snd_rst      ( arst    ),
    .pal_bank     ( bank    )
);

task sample_io;
    begin
        @(negedge clk);
        run = 1;
        @(negedge clk);
        run = 0;
    end
endtask

reg [15:0] stalled;
initial begin
    {prog[254],prog[255]} = 16'h8080;
    {prog[128],prog[129]} = 16'h8601;
    {prog[130],prog[131],prog[132]} = 24'hb76818;
    {prog[133],prog[134],prog[135]} = 24'hb76819;
    {prog[136],prog[137],prog[138]} = 24'hb76828;
    {prog[139],prog[140]} = 16'h8603;
    {prog[141],prog[142],prog[143]} = 24'hb76808;
    {prog[144],prog[145],prog[146]} = 24'h7e8000;
    {prog[248],prog[249]} = 16'h8040;
    {prog[ 0],prog[ 1],prog[ 2],prog[ 3]} = 32'h10ce1fff;
    {prog[ 4],prog[ 5],prog[ 6]} = 24'hb66810;
    {prog[ 7],prog[ 8],prog[ 9]} = 24'hb707ff;
    {prog[10],prog[11]} = 16'h8635;
    {prog[12],prog[13],prog[14]} = 24'hb763ff;
    {prog[15],prog[16],prog[17]} = 24'hb78000;
    {prog[18],prog[19],prog[20]} = 24'hb79000;
    {prog[21],prog[22],prog[23]} = 24'hb7a001;
    {prog[24],prog[25],prog[26]} = 24'hb77000;
    {prog[27],prog[28]} = 16'h1cef;
    {prog[29],prog[30]} = 16'h20fe;
    {prog[64],prog[65]} = 16'h865a;
    {prog[66],prog[67],prog[68]} = 24'hb72fff;
    prog[69] = 8'h3b;
    {sound[254],sound[255]} = 16'he000;
    {sound[0],sound[1],sound[2]} = 24'hb603ff;
    {sound[3],sound[4],sound[5]} = 24'hb703ff;
    {sound[6],sound[7]} = 16'h20fe;
    repeat(40) @(negedge clk);
    rst = 0;
    wait( mcs && ma=='hffff );
    @(negedge clk);
    stalled = ma;
    repeat(80) @(negedge clk);
    if( ma!==stalled || !srst || !arst ) $fatal(1,"reset or ROM stall");
    ready = 1;
    wait( u_main.io_we[0] );
    @(posedge clk);
    coin = 2;
    sample_io();
    if( !flip || u_main.u_io.u_dips.ram[0]!==10 ||
        u_main.u_io.u_dips.ram[1]!==7 || u_main.u_io.u_dips.ram[2]!==12 ||
        u_main.u_io.u_dips.ram[3]!==3 ) $fatal(1,"DIPs");
    if( u_main.u_io.u_aux.ram[1]!==4 || u_main.u_io.u_aux.ram[2]!==8 ||
        u_main.u_io.u_aux.ram[3]!==8 ) $fatal(1,"left sticks or test");
    sample_io();
    if( u_main.u_io.u_controls.ram[4]!==1 || u_main.u_io.u_controls.ram[6]!==2 ||
        u_main.u_io.u_controls.ram[3]!==1 ) $fatal(1,"right sticks or coin edge");
    start = 2;
    sample_io();
    if( u_main.u_io.u_controls.ram[3]!==0 || u_main.u_io.u_controls.ram[5]!==12 )
        $fatal(1,"start");
    sample_io();
    if( u_main.u_io.u_controls.ram[5]!==8 ) $fatal(1,"start impulse");
    wait( bank && u_main.irq_en && !srst && !arst );
    repeat(250) @(negedge clk);
    tick = 1;
    @(negedge clk);
    tick = 0;
    wait( done && responses==1 && checked );
    if( writes!=1 || u_main.irq!==0 ) $fatal(1,"writes or IRQ");
    $display("PASS");
    $finish;
end

initial begin
    #300000;
    $fatal(1,"timeout ma=%h sa=%h writes=%d sound=%d irq=%b done=%b",ma,sa,writes,responses,u_main.irq,done);
end

endmodule
