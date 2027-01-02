`timescale 1ns/1ps
module test;

reg clk=0;
always #5 clk=~clk;
reg rst=1, cen=1, enable=1, ready=1, mr_n=1;
reg ext_halt=0, irq=0, nmi=0;
wire [15:0] addr;
wire [7:0] din, dout, opcode_raw;
wire e,vma,wr,done,instruction_end,opcode_fetch,ba;
wire [7:0] opcode = opcode_raw==8'h02 ? 8'h01 : opcode_raw;
reg [7:0] mem[0:65535];
integer writes=0, timeout;
reg found, saw_raw_opcode=0;

assign din=mem[addr];
always @(posedge clk) begin
    if(opcode_fetch && addr==16'h0106) begin
        if(opcode_raw!==8'h02 || opcode!==8'h01) begin $display("FAIL decode event raw=%02x decoded=%02x",opcode_raw,opcode); $fatal(1); end
        saw_raw_opcode=1;
    end
    if(done) begin
        if(!e || !vma) begin $display("FAIL done without public E/VMA"); $fatal(1); end
        if(wr) begin mem[addr]<=dout; writes<=writes+1; end
    end
end

wire [15:0] legacy_addr;
wire [7:0] legacy_din = legacy_addr==16'h0106 ? 8'h01 : mem[legacy_addr];
reg legacy_found=0;

always @(posedge clk) begin
    if(!rst && legacy.u_ctrl.uaddr==12'h010 && legacy.u_regs.pc==16'h0107) begin
        if(legacy.u_regs.cc[3:0]!==4'b1001)
            $fatal(1,"MC6801 CPX expected negative and borrow, got %h",legacy.u_regs.cc);
        legacy_found <= 1;
    end
end

jt680x legacy(
    .rst        ( rst         ),
    .clk        ( clk         ),
    .cen        ( cen         ),
    .addr       ( legacy_addr ),
    .din        ( legacy_din  ),
    .dout       (             ),
    .wr         (             ),
    .opcode     ( 8'd0        ),
    .opcode_raw (             ),
    .ni         (             ),
    .halt       (             ),
    .vma        (             ),
    .irq_ack    (             ),
    .ext_halt   ( ext_halt    ),
    .ba         (             ),
    .irq        ( irq         ),
    .nmi        ( nmi         ),
    .irq_icf    ( 1'b0        ),
    .irq_ocf    ( 1'b0        ),
    .irq_tof    ( 1'b0        ),
    .irq_sci    ( 1'b0        ),
    .irq_cmf    ( 1'b0        ),
    .irq2       ( 1'b0        )
);

jt6802 #(
    .EXT_DECODE ( 1 )
) dut(
    .rst             ( rst             ),
    .cpu_rst         ( 1'b0            ),
    .clk             ( clk             ),
    .cen             ( cen             ),
    .enable          ( enable          ),
    .ready           ( ready           ),
    .mr_n            ( mr_n            ),
    .din             ( din             ),
    .opcode          ( opcode          ),
    .opcode_raw      ( opcode_raw      ),
    .addr            ( addr            ),
    .dout            ( dout            ),
    .e               ( e               ),
    .vma             ( vma             ),
    .wr              ( wr              ),
    .done            ( done            ),
    .instruction_end ( instruction_end ),
    .opcode_fetch    ( opcode_fetch    ),
    .ext_halt        ( ext_halt        ),
    .ba              ( ba              ),
    .irq             ( irq             ),
    .nmi             ( nmi             )
);

integer i;
initial begin
    for(i=0;i<65536;i=i+1) mem[i]=8'h01;
    mem[16'hfffe]=8'h01; mem[16'hffff]=8'h00;
    mem[16'h0100]=8'hce; mem[16'h0101]=8'h12; mem[16'h0102]=8'h00;
    mem[16'h0103]=8'h8c; mem[16'h0104]=8'h12; mem[16'h0105]=8'h01;
    mem[16'h0106]=8'h02;
    repeat(5) @(negedge clk); rst=0;
    timeout=0; found=0;
    while(!found && timeout<1000) begin
        @(posedge clk); timeout=timeout+1;
        if(dut.u_cpu.u_ctrl.uaddr==13'h0020 && dut.u_cpu.u_regs.pc==16'h0107) found=1;
    end
    if(!found) begin $display("FAIL translated opcode did not dispatch, raw=%02x U=%03x",opcode_raw,dut.u_cpu.u_ctrl.uaddr); $fatal(1); end
    if(!saw_raw_opcode) begin $display("FAIL decoded instruction never exposed its raw opcode fetch"); $fatal(1); end
    if({dut.u_cpu.u_regs.n,dut.u_cpu.u_regs.z,dut.u_cpu.u_regs.v,dut.u_cpu.u_regs.c} !== 4'b0000) begin
        $display("FAIL translated path disturbed CPX flags %b",{dut.u_cpu.u_regs.n,dut.u_cpu.u_regs.z,dut.u_cpu.u_regs.v,dut.u_cpu.u_regs.c}); $fatal(1);
    end
    repeat(40) @(negedge clk);
    if(!legacy_found) $fatal(1,"Concurrent MC6801 did not retire CPX");
    $display("PASS: concurrent MC6801 and MC6802 CPX flags and external opcode translation");
    $finish;
end
endmodule
