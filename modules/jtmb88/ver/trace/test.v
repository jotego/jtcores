`timescale 1ns / 1ps

// Replays a MAME trace of an MB88xx (records from trace2hex.py) against jtmb88.
// Before each instruction the bench compares the address, A, X, Y, the stack
// pointer, the EN/DIS register, ST/ZF/CF, VF, SF, TH:TL, SB and the machine
// cycles since the first record. The IRQ pin, the K and R inputs and the TC
// pulses come from the record of the same instruction. The RTL starts from
// reset and the comparison begins when it reaches the address of the first
// record.
//
// Files read from the run folder: rom.hex (1kB program), trace.hex (records)
// Both are made by mktrace.sh and run.sh (see README.md)
// Macros:
//   SIVAL      level of the SI pin (default 1)
//   EXP_REC    if defined, expected number of records. EXP_V2/V4/V6 give the
//              expected entries to each interrupt vector (default 0)
//   DUMP       write test.lxt

module test;

`ifndef SIVAL
    `define SIVAL 1
`endif
`ifndef EXP_V2
    `define EXP_V2 0
`endif
`ifndef EXP_V4
    `define EXP_V4 0
`endif
`ifndef EXP_V6
    `define EXP_V6 0
`endif

reg         rst=1, clk=0, cen=0;
reg  [ 3:0] k_in=0;
reg  [15:0] r_in=0;
reg         irq_n=1, tc_n=1, idle_l=0, aligned=0, bad;
integer     fd, nread, idx=0, ncyc=0, cyc0=0, i, tc_cnt=0, stall=0, shown=0;
integer     e_core=0, e_cyc=0, e_vf=0, e_sf=0, e_t=0, e_sb=0, nv2=0, nv4=0, nv6=0, ntc=0;
reg  [31:0] c_cyc, rcyc;
reg  [10:0] c_addr;
reg  [ 3:0] c_a, c_x, c_y, c_th, c_tl, c_sb, c_k;
reg  [ 1:0] c_si;
reg  [ 7:0] c_pio;
reg  [ 4:0] c_fl;
reg  [15:0] c_r;
reg         c_irq, c_tc;
wire [ 9:0] rom_addr;
wire [ 7:0] rom_data;
wire        start, idle_end, sival;

assign start    = uut.mc && !uut.idle && !uut.ph2;
assign idle_end = idle_l && !uut.idle;
assign sival    = `SIVAL;

task rdrec;
begin
    nread = $fscanf(fd, "%h %h %h %h %h %h %h %h %h %h %h %h %h %h %h\n",
        c_cyc, c_addr, c_a, c_x, c_y, c_si, c_pio, c_fl, c_th, c_tl, c_sb, c_k, c_r, c_irq, c_tc);
    if( nread != 15 ) begin
        $display("%0d instructions compared; vector 2/4/6 entries: %0d/%0d/%0d; TC pulses %0d", idx, nv2, nv4, nv6, ntc);
        $display("mismatches: core=%0d cycles=%0d vf=%0d sf=%0d timer=%0d sb=%0d", e_core, e_cyc, e_vf, e_sf, e_t, e_sb);
`ifdef EXP_REC
        if( idx != `EXP_REC || nv2 != `EXP_V2 || nv4 != `EXP_V4 || nv6 != `EXP_V6 ) begin
            $display("FAIL: expected %0d records and %0d/%0d/%0d interrupts",
                `EXP_REC, `EXP_V2, `EXP_V4, `EXP_V6);
            e_core = e_core+1;
        end
`endif
        if( (e_core+e_cyc+e_vf+e_sf+e_t+e_sb)==0 && idx>0 ) $display("PASS"); else $display("FAIL");
        $finish;
    end
end
endtask

`ifdef DUMP
initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end
`endif

initial begin
    fd = $fopen("trace.hex","r");
    if( fd == 0 ) begin
        $display("FAIL: cannot open trace.hex");
        $finish;
    end
    rdrec;
    for( i=0; i<64; i=i+1 ) uut.ram[i] = 0; // MAME clears the RAM at start up
    #100 rst = 0;
end

always #5 clk = ~clk;
always @(posedge clk) cen <= ~cen;

always @(posedge clk) begin
    stall <= uut.exec ? 0 : stall+1;
    if( stall > 1000 ) begin
        $display("FAIL: the CPU stopped at record %0d", idx);
        $finish;
    end
    idle_l <= uut.idle;
    if( !rst && uut.mc ) ncyc <= ncyc + 1;
    if( cen && tc_cnt>0 ) begin
        tc_cnt <= tc_cnt-1;
        if( tc_cnt==1 ) tc_n <= 1;
    end
    if( !rst && start && !aligned && uut.pc==c_addr ) begin
        aligned = 1;
        cyc0    = ncyc;
    end
    if( !rst && start && aligned ) begin
        bad  = 0;
        rcyc = ncyc - cyc0;
        if( c_addr!==uut.pc || c_a!==uut.a || c_x!==uut.x || c_y!==uut.y || c_si!==uut.si_ptr ||
            c_pio!==uut.pio || c_fl[2:0]!=={uut.cf,uut.zf,uut.st} ) begin e_core=e_core+1; bad=1; end
        if( c_cyc !== rcyc                  ) begin e_cyc=e_cyc+1; bad=1; end
        if( c_fl[3] !== uut.vf              ) begin e_vf=e_vf+1;   bad=1; end
        if( c_fl[4] !== uut.sf              ) begin e_sf=e_sf+1;   bad=1; end
        if( {c_th,c_tl} !== {uut.th,uut.tl} ) begin e_t=e_t+1;     bad=1; end
        if( c_sb !== uut.sb                 ) begin e_sb=e_sb+1;   bad=1; end
        if( bad && shown<20 ) begin
            shown = shown+1;
            $display("MISMATCH #%0d exp cyc=%0d %03X A%X X%X Y%X SI%0d PIO%02X F%02X T%X%X SB%X / rtl cyc=%0d %03X A%X X%X Y%X SI%0d PIO%02X F%02X T%X%X SB%X",
                idx, c_cyc, c_addr, c_a, c_x, c_y, c_si, c_pio, c_fl, c_th, c_tl, c_sb,
                rcyc, uut.pc, uut.a, uut.x, uut.y, uut.si_ptr, uut.pio,
                {uut.sf,uut.vf,uut.cf,uut.zf,uut.st}, uut.th, uut.tl, uut.sb);
        end
    end
    if( !rst && aligned && uut.take ) begin
        if( uut.take_set[2] ) nv2=nv2+1; else if( uut.take_set[1] ) nv4=nv4+1; else nv6=nv6+1;
    end
    // the inputs for the next instruction are applied when the current one ends
    if( !rst && aligned && (uut.exec || idle_end) && !uut.take ) begin
        idx = idx + 1;
        rdrec;
        irq_n <= ~c_irq;
        k_in  <= c_k;
        r_in  <= c_r;
        if( c_tc ) begin
            tc_n   <= 0;
            tc_cnt <= 3;
            ntc     = ntc+1;
        end
    end
end

jtframe_prom #(.AW(10),.SIMHEX("rom.hex")) u_rom(
    .clk        ( clk       ),
    .cen        ( 1'b1      ),
    .data       ( 8'd0      ),
    .rd_addr    ( rom_addr  ),
    .wr_addr    ( 10'd0     ),
    .we         ( 1'b0      ),
    .q          ( rom_data  )
);

jtmb88 uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( k_in      ),
    .o_out      (           ),
    .p_out      (           ),
    .r_in       ( r_in      ),
    .r_out      (           ),
    .o_we       (           ),
    .p_we       (           ),
    .r_we       (           ),
    .irq_n      ( irq_n     ),
    .tc_n       ( tc_n      ),
    .sc_n       ( 1'b1      ),
    .si         ( sival     ),
    .so         (           )
);

endmodule
