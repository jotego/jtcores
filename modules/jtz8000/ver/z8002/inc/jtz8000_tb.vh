// Shared test bench body for the jtz8000 benches (functional, timing, bus,
// wrappers). Include it inside "module test;". See ver/CONTRACT.md.
//
// It provides:
//  - clk, rst, cen (one step every CEN_DIV clocks; 4 steps per Z8000 T-state)
//  - a big-endian 64 kB memory: mem[word], even byte address = high byte
//  - NVI control: a write to FFF0 raises nvi, a write to FFF2 clears it
//  - the NVI acknowledge returns nvi_id on din (status 0110)
//  - wait_r drives the core WAIT input (active high), see the bus observer
//  - the microcode ROM: an instance of the RTL jtz8000_ucode
//  - the CPU instance, called uut; `CPU is the path of the checked core
//
// Macros:
//  JTZ_STUB      the behavioural stub in ver/z8002/stub (bench self-test)
//  JTZ_WRAP      jtz8000 (core + ROM + cenwrap) with a slow memory
//  JTZ_DUAL      jtz8000_dual: CPU 0 is checked, CPU 1 runs the same program
//                from its own memory (mem1) with another latency
//  OKLAT         wrapper modes: memory latency, 0 to OKLAT clocks after AS
//                (default 40: the capture step comes about 18 clocks after AS)
//  TIGHT_DIN     din is valid only around the capture step (step 9, +4k)
//  JTZ_WRAP_FAST JTZ_WRAP with OKLAT=0 and CEN_DIV=2
//  CEN_DIV       clocks per cen step (default 2, at least 2: the core needs an
//                idle clock between steps, sim_ni is registered and TIGHT_DIN
//                needs a clock inside the step). The wrappers with OKLAT>0
//                use 4, the minimum for the cenwrap replay
//  Z8002_UCODE_*  come from z8002_cfg.vh (jtframe ucode); jtz8000_ucode loads
//                z8002.uc from the simulation folder

// JTZ_WRAP_FAST: jtz8000 with a memory that answers at once (OKLAT=0),
// at CEN_DIV=2
`ifdef JTZ_WRAP_FAST
    `define JTZ_WRAP
    `ifndef OKLAT
        `define OKLAT 0
    `endif
`endif
`ifndef OKLAT
    `define OKLAT 40
`endif
// The core needs an idle clock between steps (CEN_DIV>=2); the latency replay
// of jtz8000_cenwrap needs CEN_DIV>=4
`ifndef CEN_DIV
    `ifdef JTZ_WRAP
        `define CEN_DIV (`OKLAT>0 ? 4 : 2)
    `elsif JTZ_DUAL
        `define CEN_DIV (`OKLAT>0 ? 4 : 2)
    `else
        `define CEN_DIV 2
    `endif
`endif

`ifdef JTZ_STUB
    `define Z8002_UCODE_AW    8
    `define Z8002_UCODE_DW    8
`else
    `include "z8002_cfg.vh"
`endif

`ifdef JTZ_WRAP
    `define CPU uut.u_core
    `define JTZ_SLOWMEM
`elsif JTZ_DUAL
    `define CPU uut.u_core0
    `define JTZ_SLOWMEM
`else
    `define CPU uut
`endif

localparam UAW=`Z8002_UCODE_AW, UDW=`Z8002_UCODE_DW;
localparam [15:0] NVI_SET=16'hFFF0, NVI_CLR=16'hFFF2;
localparam [3:0]  ST_NVIACK=4'b0110;
localparam        CAPTURE=9;    // data capture step (contract)

reg         clk=0, rst=1, cen=0, nvi=0, wait_r;
reg  [15:0] mem[0:32767];
reg  [15:0] nvi_id=16'hA5C3;
wire [15:0] addr, dout;
reg  [15:0] din;
wire        rd, wr, bw, as, ds, ns, bcap, cdrop;
wire [ 3:0] st;
integer     cen_cnt=0, clk_div=0;

initial begin
`ifndef ALLOW_CEN1  // only for the cdrop negative control in stub/negative.sh
    if( `CEN_DIV<2 ) begin
        $display("CEN_DIV must be at least 2\nFAIL");
        $finish;
    end
`endif
`ifdef JTZ_SLOWMEM
    if( `OKLAT>0 && `CEN_DIV<4 ) begin
        $display("the cenwrap latency replay needs CEN_DIV>=4 when OKLAT>0\nFAIL");
        $finish;
    end
`endif
end

always #5 clk = ~clk;

always @(posedge clk) begin
    clk_div <= clk_div==`CEN_DIV-1 ? 0 : clk_div+1;
    cen     <= clk_div==`CEN_DIV-1;
end

always @(posedge clk) if(cen) cen_cnt <= cen_cnt+1;

// Bus observer. A transaction starts on the step where AS becomes active.
// cur_step is the step of the current transaction during the present cen
// interval (0 = the step in which AS went active). It counts cen steps, so
// it keeps counting while WAIT freezes the core. AS and DS are active high
// (contract); their reset levels are still taken as the idle levels.
reg         as_idle=0, ds_idle=0, as_prev=0;
integer     tr_step=999, tr_count=0;
reg         inject=0;       // drive WAIT on every transaction
integer     wait_k=0;       // window mode: extra T-states per transaction
reg  [31:0] wait_mask=0;    // mask mode (wait_k==0): WAIT high on these steps
wire        as_on = (as ^ as_idle)===1'b1;
wire        ds_on = (ds ^ ds_idle)===1'b1;
wire        tr_first = as_on && !as_prev;
wire [31:0] cur_step = tr_first ? 0 : tr_step;

always @(posedge clk) if(rst) begin
    as_idle <= as;
    ds_idle <= ds;
end

always @(posedge clk) if(cen) begin
    as_prev <= as_on;
    tr_step <= tr_first ? 1 : (tr_step<999 ? tr_step+1 : tr_step);
    if( tr_first ) tr_count <= tr_count+1;
end

// Window mode: WAIT high from step 4 (T2) for 4k steps, exactly k samples for
// any sampling step inside T2. Mask mode pins the sampling step.
always @* begin
    wait_r = 0;
    if( inject && !rst ) begin
        if( wait_k>0 ) wait_r = cur_step>=4 && cur_step<4+4*wait_k;
        else wait_r = cur_step<32 && wait_mask[cur_step[4:0]];
    end
end

`ifndef JTZ_SLOWMEM
// Ideal memory: din follows addr one clock later. With TIGHT_DIN it is only
// valid during the capture step (shifted by the injected WAIT states).
// (mask mode: WAIT at step 5, the contract's sampling step, adds one T-state)
wire [31:0] cap_step = CAPTURE + (!inject ? 0 : wait_k>0 ? 4*wait_k : wait_mask[5] ? 4 : 0);

// The NVI acknowledge keeps rd low: the identifier is driven while st=0110
always @(posedge clk) begin
    din <= 16'hxxxx;
    if( st==ST_NVIACK ) din <= nvi_id;
    else if( rd ) begin
`ifdef TIGHT_DIN
        if( cur_step==cap_step ) din <= mem[addr[15:1]];
`else
        din <= mem[addr[15:1]];
`endif
    end
end

always @(posedge clk) if(cen && wr && !rst) mem_write(addr, dout, bw);
wire ok = 1'b1;
`else
// Slow memory for the wrappers: ok rises 0 to OKLAT clocks after AS
reg         as_d=0, ok=0;
integer     okcnt=0, oklat=0;
reg  [15:0] lfsr=16'hACE1;

always @(posedge clk) begin
    as_d  <= as;
    lfsr  <= {lfsr[14:0], lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
    if( as && !as_d ) begin
        okcnt <= 0;
        oklat <= lfsr % (`OKLAT+1);
    end else if( okcnt<1000 ) okcnt <= okcnt+1;
    ok  <= (rd || wr) && !(as && !as_d) && okcnt>=oklat;
    din <= 16'hxxxx;
    if( st==ST_NVIACK ) din <= nvi_id; else if( rd ) din <= mem[addr[15:1]];
    if( wr && ok && !rst ) mem_write(addr, dout, bw);
end
`endif

task mem_write(input [15:0] a, input [15:0] d, input b);
    begin
        if( b ) begin
            if( a[0] ) mem[a[15:1]][ 7:0] <= d[7:0];
            else       mem[a[15:1]][15:8] <= d[15:8];
        end else begin
            mem[a[15:1]] <= d;
        end
        if( a==NVI_SET ) nvi <= 1;
        if( a==NVI_CLR ) nvi <= 0;
    end
endtask

always @(posedge clk) if(rst) nvi <= 0;

`ifdef JTZ_STUB
jtz8000_stub uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .bwait      ( wait_r    ),
    .nvi        ( nvi       ),
    .din        ( din       ),
    .ucode_data ( 8'd0      ),
    .addr       ( addr      ),
    .dout       ( dout      ),
    .rd         ( rd        ),
    .wr         ( wr        ),
    .bw         ( bw        ),
    .as         ( as        ),
    .ds         ( ds        ),
    .st         ( st        ),
    .ns         ( ns        ),
    .bcap       ( bcap      ),
    .ucode_addr (           )
);
assign cdrop = 0;   // the stub has no step pipeline
`elsif JTZ_WRAP
jtz8000 uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .bwait      ( wait_r    ),
    .nvi        ( nvi       ),
    .ok         ( ok        ),
    .din        ( din       ),
    .addr       ( addr      ),
    .dout       ( dout      ),
    .rd         ( rd        ),
    .wr         ( wr        ),
    .bw         ( bw        ),
    .as         ( as        ),
    .ds         ( ds        ),
    .st         ( st        ),
    .ns         ( ns        )
);
assign bcap  = `CPU.bcap;
assign cdrop = `CPU.cdrop;
`elsif JTZ_DUAL
// CPU 1: own memory, a fixed latency different from CPU 0's
reg  [15:0] mem1[0:32767];
wire [15:0] addr1, dout1;
reg  [15:0] din1;
wire        rd1, wr1, bw1, as1, ds1, ns1;
wire [ 3:0] st1;
reg         ok1=0, nvi1=0, as1_d=0;
integer     ok1cnt=0;

always @(posedge clk) begin
    as1_d <= as1;
    if( as1 && !as1_d ) ok1cnt <= 0; else if( ok1cnt<1000 ) ok1cnt <= ok1cnt+1;
    ok1  <= (rd1 || wr1) && !(as1 && !as1_d) && ok1cnt>=3;
    din1 <= 16'hxxxx;
    if( st1==ST_NVIACK ) din1 <= nvi_id; else if( rd1 ) din1 <= mem1[addr1[15:1]];
    if( wr1 && ok1 && !rst ) begin
        if( bw1 ) begin
            if( addr1[0] ) mem1[addr1[15:1]][ 7:0] <= dout1[7:0];
            else           mem1[addr1[15:1]][15:8] <= dout1[15:8];
        end else mem1[addr1[15:1]] <= dout1;
        if( addr1==NVI_SET ) nvi1 <= 1;
        if( addr1==NVI_CLR ) nvi1 <= 0;
    end
    if( rst ) nvi1 <= 0;
end

jtz8000_dual uut(
    .clk        ( clk       ),
    .rst0       ( rst       ),
    .cen0       ( cen       ),
    .bwait0     ( wait_r    ),
    .nvi0       ( nvi       ),
    .ok0        ( ok        ),
    .din0       ( din       ),
    .addr0      ( addr      ),
    .dout0      ( dout      ),
    .rd0        ( rd        ),
    .wr0        ( wr        ),
    .bw0        ( bw        ),
    .as0        ( as        ),
    .ds0        ( ds        ),
    .st0        ( st        ),
    .ns0        ( ns        ),
    .rst1       ( rst       ),
    .cen1       ( cen       ),
    .bwait1     ( 1'b0      ),
    .nvi1       ( nvi1      ),
    .ok1        ( ok1       ),
    .din1       ( din1      ),
    .addr1      ( addr1     ),
    .dout1      ( dout1     ),
    .rd1        ( rd1       ),
    .wr1        ( wr1       ),
    .bw1        ( bw1       ),
    .as1        ( as1       ),
    .ds1        ( ds1       ),
    .st1        ( st1       ),
    .ns1        ( ns1       )
);
assign bcap  = `CPU.bcap;
assign cdrop = uut.u_core0.cdrop | uut.u_core1.cdrop;
`else
// the RTL microcode ROM: index ROM (z8002.uc) plus dictionary, parameters
// from z8002_cfg.vh
wire [UDW-1:0] ucode_data;
wire [UAW-1:0] ucode_addr;

jtz8000_ucode u_ucode(
    .clk        ( clk       ),
    .addr0      ( ucode_addr),
    .q0         ( ucode_data),
    .addr1      ( {UAW{1'b0}} ),
    .q1         (           )
);

jtz8000_core #(.UCODE_AW(UAW),.UCODE_DW(UDW)) uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .bwait      ( wait_r    ),
    .nvi        ( nvi       ),
    .din        ( din       ),
    .ucode_data ( ucode_data),
    .addr       ( addr      ),
    .dout       ( dout      ),
    .rd         ( rd        ),
    .wr         ( wr        ),
    .bw         ( bw        ),
    .as         ( as        ),
    .ds         ( ds        ),
    .st         ( st        ),
    .ns         ( ns        ),
    .bcap       ( bcap      ),
    .cdrop      ( cdrop     ),
    .ucode_addr ( ucode_addr)
);
`endif

// cdrop: the core ignored a cen that came right after a step. Sticky; every
// bench fails at the end when it was ever seen (check_cdrop).
reg cdrop_seen=0;
always @(posedge clk) if( !rst && cdrop===1'b1 && !cdrop_seen ) begin
    cdrop_seen <= 1;
    $display("cdrop at %0t: the core ignored a cen step (cen too close to the previous step)", $time);
end

function integer check_cdrop(input integer dummy);
    begin
        check_cdrop = 0;
        if( cdrop_seen ) begin
            $display("cdrop was high: CPU steps were lost");
            check_cdrop = 1;
        end
    end
endfunction

// register access
function [15:0] cpu_reg(input integer n);
    cpu_reg = `CPU.u_regs.r[n];
endfunction

function [15:0] cpu_fcw(input integer dummy);
    cpu_fcw = `CPU.u_regs.fcw;
endfunction

function [15:0] cpu_psap(input integer dummy);
    cpu_psap = `CPU.u_regs.psap;
endfunction

function [7:0] mem_byte(input [15:0] a);
    mem_byte = a[0] ? mem[a[15:1]][7:0] : mem[a[15:1]][15:8];
endfunction

// reset sequence: hold rst for 6 T-states (the Z8002 needs 5 clocks),
// release it on a cen boundary
task cpu_reset;
    begin
        rst = 1;
        repeat(24*`CEN_DIV) @(posedge clk);
        @(negedge clk);
        while(!(clk_div==`CEN_DIV-1)) @(negedge clk);
        rst = 0;
    end
endtask
