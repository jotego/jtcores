`timescale 1ns / 1ps

// Per-instruction tests for jtmb88. init.go writes one program per case
// (rom.hex, 1kB each) and the expected values (cases.txt, -1 = not checked).
// Each case starts from reset with cleared RAM and runs until the CPU is about
// to execute the HALT address. The state is checked at that moment, including
// the number of machine cycles since reset and the port write strobes.
//
// Macros (one run each, see .simunit):
//   OPS_MB8843  default parameters (MB8843/44)
//   OPS_CEN1    CEN_DIV=1: cen is a machine-cycle enable
//   OPS_MB8841  ROMW=11, RAMW=7 (MB8841/42)
//   DUMP        write test.lxt

module test;

`ifdef OPS_CEN1
localparam CEN_DIV=1;
`else
localparam CEN_DIV=6;
`endif
`ifdef OPS_MB8841
localparam ROMW=11, RAMW=7;
`else
localparam ROMW=10, RAMW=6;
`endif

localparam NEXP=27, NSTIM=9, NFIELD=NEXP+NSTIM, NCASES=126, MAXCYC=600;

reg         rst=1, clk=0, cen=0;
reg  [ 6:0] cnum=0;
reg  [ 3:0] k_in=0;
reg  [15:0] r_in=16'hffff;
reg         irq_n=1, tc_n=1, sc_n=1, si=1, done=0;
integer     ncyc=0, fd, i, nread, errors=0, ncases=0, irq_cnt=0, tc_cnt=0;
integer     owc=0, pwc=0, rwc=0, rwm=0;
integer     v[0:NFIELD-1];
// stimulus
integer     irq_at=-1, irq_w=-1, irq2_at=-1, tc_pulses=0, tc_w=-1, sc_pulses=0;
wire [ROMW-1:0] rom_addr;
wire [ 7:0] rom_data, o_out;
wire [ 3:0] p_out, r_we;
wire [15:0] r_out;
wire [16:0] prom_addr;
wire        start, o_we, p_we, so;

assign prom_addr = {cnum, rom_addr[9:0]};
assign start     = uut.mc && !uut.idle && !uut.ph2;

`ifdef DUMP
initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end
`endif

always #5 clk = ~clk;
always @(posedge clk) cen <= ~cen;

// IRQ, TC and SC waveforms. Edges are placed on machine-cycle boundaries and
// pulse widths are counted in cen pulses
always @(posedge clk) begin
    if( rst ) begin
        ncyc    <= 0;
        irq_n   <= irq_at!=0;
        irq_cnt <= 0;
        tc_n    <= 1;
        tc_cnt  <= 0;
        sc_n    <= 1;
    end else if( cen ) begin
        if( irq_cnt>0 ) begin
            irq_cnt <= irq_cnt-1;
            if( irq_cnt==1 ) irq_n <= 1;
        end
        if( tc_cnt>0 ) begin
            tc_cnt <= tc_cnt-1;
            if( tc_cnt==1 ) tc_n <= 1;
        end
        if( uut.mc ) begin
            ncyc <= ncyc+1;
            if( ncyc==irq_at || ncyc==irq2_at ) begin
                irq_n   <= 0;
                irq_cnt <= irq_w;
            end
            if( ncyc>=10 && ncyc<10+2*tc_pulses && ncyc[0]==0 ) begin
                tc_n   <= 0;
                tc_cnt <= tc_w<0 ? CEN_DIV : tc_w;
            end
            if( ncyc>=10 && ncyc<10+6*sc_pulses ) begin
                if( (ncyc-10)%6==0 ) sc_n <= 0;
                if( (ncyc-10)%6==3 ) sc_n <= 1;
            end
        end
    end
end

// port strobe counters
always @(posedge clk) begin
    if( rst ) begin
        owc <= 0;
        pwc <= 0;
        rwc <= 0;
        rwm <= 0;
    end else begin
        if( o_we      ) owc <= owc+1;
        if( p_we      ) pwc <= pwc+1;
        if( r_we!=0   ) rwc <= rwc+1;
        rwm <= rwm | r_we;
    end
end

task check( input integer exp, input integer rtl, input [8*4-1:0] name );
    if( exp != -1 && exp != rtl ) begin
        $display("FAIL case %0d: %0s exp %0d got %0d", cnum, name, exp, rtl);
        errors = errors+1;
    end
endtask

initial begin
    fd = $fopen("cases.txt","r");
    if( fd == 0 ) begin
        $display("FAIL: cannot open cases.txt");
        $finish;
    end
    while( !$feof(fd) ) begin
        nread = $fscanf(fd,"%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n",
            v[0],v[1],v[2],v[3],v[4],v[5],v[6],v[7],v[8],v[9],v[10],v[11],v[12],v[13],v[14],v[15],v[16],
            v[17],v[18],v[19],v[20],v[21],v[22],v[23],v[24],v[25],v[26],v[27],v[28],v[29],v[30],v[31],
            v[32],v[33],v[34],v[35]);
        if( nread != NFIELD ) begin
            if( nread > 0 ) begin $display("FAIL: bad line in cases.txt"); errors=errors+1; end
        end else begin
            k_in      = v[NEXP+0][3:0];
            r_in      = v[NEXP+1][15:0];
            si        = v[NEXP+2][0];
            irq_at    = v[NEXP+3];
            irq_w     = v[NEXP+4];
            irq2_at   = v[NEXP+5];
            tc_pulses = v[NEXP+6];
            tc_w      = v[NEXP+7];
            sc_pulses = v[NEXP+8];
            rst = 1;
            repeat(4) @(posedge clk);
            for( i=0; i<2**RAMW; i=i+1 ) uut.ram[i] = 0;
            @(posedge clk) rst = 0;
            done = 0;
            while( !done ) begin
                @(posedge clk);
                if( start && uut.pc == v[0][10:0] ) done = 1;
                if( ncyc > MAXCYC ) begin
                    $display("FAIL case %0d: HALT at %X not reached", cnum, v[0]);
                    errors = errors+1;
                    done = 1;
                end
            end
            check( v[ 1], ncyc,      "cyc" );
            check( v[ 2], uut.a,     "a"   );
            check( v[ 3], uut.x,     "x"   );
            check( v[ 4], uut.y,     "y"   );
            check( v[ 5], uut.si_ptr,"si"  );
            check( v[ 6], uut.pio,   "pio" );
            check( v[ 7], uut.st,    "st"  );
            check( v[ 8], uut.zf,    "zf"  );
            check( v[ 9], uut.cf,    "cf"  );
            check( v[10], uut.vf,    "vf"  );
            check( v[11], uut.sf,    "sf"  );
            check( v[12], o_out,     "o"   );
            check( v[13], p_out,     "p"   );
            check( v[14], r_out,     "r"   );
            check( v[15], uut.th,    "th"  );
            check( v[16], uut.tl,    "tl"  );
            check( v[17], uut.sb,    "sb"  );
            if( v[18] != -1 ) check( v[19], uut.ram[v[18][RAMW-1:0]], "ram1" );
            if( v[20] != -1 ) check( v[21], uut.ram[v[20][RAMW-1:0]], "ram2" );
            check( v[22], owc,       "owc" );
            check( v[23], pwc,       "pwc" );
            check( v[24], rwc,       "rwc" );
            check( v[25], rwm,       "rwm" );
            check( v[26], so,        "so"  );
            ncases = ncases+1;
            cnum   = cnum+1;
        end
    end
    $display("%0d cases, %0d errors", ncases, errors);
    if( ncases != NCASES ) begin
        $display("FAIL: expected %0d cases", NCASES);
        errors = errors+1;
    end
    if( errors==0 ) $display("PASS"); else $display("FAIL");
    $finish;
end

jtframe_prom #(.AW(17),.SIMHEX("rom.hex")) u_rom(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( prom_addr ),
    .wr_addr    ( 17'd0     ),
    .we         ( 1'b0      ),
    .q          ( rom_data  )
);

jtmb88 #(
    .ROMW       ( ROMW      ),
    .RAMW       ( RAMW      ),
    .CEN_DIV    ( CEN_DIV   )
) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( k_in      ),
    .o_out      ( o_out     ),
    .p_out      ( p_out     ),
    .r_in       ( r_in      ),
    .r_out      ( r_out     ),
    .o_we       ( o_we      ),
    .p_we       ( p_we      ),
    .r_we       ( r_we      ),
    .irq_n      ( irq_n     ),
    .tc_n       ( tc_n      ),
    .sc_n       ( sc_n      ),
    .si         ( si        ),
    .so         ( so        )
);

endmodule
