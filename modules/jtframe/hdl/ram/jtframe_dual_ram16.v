/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 25-1-2021 */

// Generic 16-bit dual port RAM with clock enable
// parameters:
//      AW      => Address bit width, 10 for 2kB
//      SIMFILE => binary file to load during simulation
//      SIMHEXFILE => hexadecimal file to load during simulation
//      LATCHn_IN  => Register port n address, data and we before the RAM.
//                    Adds one clock cycle of latency.
//      LATCHn_OUT => Register port n output data after the RAM. Adds one
//                    clock cycle of latency.

module jtframe_dual_ram16 #(parameter AW=10,
    SIMFILE="",
    SIMHEXFILE_LO="", SIMHEXFILE_HI="",
    SYNFILE_LO="",    SYNFILE_HI="",
    ENDIAN=0,
    VERBOSE=0,          // set to 1 to display memory writes
    VERBOSE_OFFSET=0,   // value added to the address when displaying
    LATCH0_IN=0,        // latch: inputs on port 0; adds one clock cycle
    LATCH0_OUT=0,       // latch: outputs on port 0; adds one clock cycle
    LATCH1_IN=0,        // latch: inputs on port 1; adds one clock cycle
    LATCH1_OUT=0        // latch: outputs on port 1; adds one clock cycle
)(
    // Port 0
    input          clk0,
    input   [15:0] data0,
    input   [AW:1] addr0,
    input   [ 1:0] we0,
    output  [15:0] q0,
    // Port 1
    input          clk1,
    input   [15:0] data1,
    input   [AW:1] addr1,
    input   [ 1:0] we1,
    output  [15:0] q1
);

localparam LO_BYTE = ENDIAN ? 1 : 0;
localparam HI_BYTE = ENDIAN ? 0 : 1;

`ifdef SIMULATION
generate
    if( VERBOSE==1 ) begin
        `ifdef VERILATOR
            initial begin
                $display("WARNING: Producing large outputs with the $display task in verilator");
                $display("is known to produce corrupted text at least up to verilator version 5.006");
                $display("https://github.com/verilator/verilator/issues/3799");
            end
        `endif
        reg [AW:1] al;
        reg [15:0] dl;
        reg [ 1:0] wel;
        always @(posedge clk0) begin
            al  <= addr0;
            dl  <= data0;
            wel <= we0;
            if( al!=addr0 || dl!=data0 || wel!=we0 ) begin
                if(we0[0]) $display("%m %0X=%X", { {32-AW{1'b0}}, addr0,1'b0}+VERBOSE_OFFSET,data0[7:0]);
                if(we0[1]) $display("%m %0X=%X", { {32-AW{1'b0}}, addr0,1'b1}+VERBOSE_OFFSET,data0[15:8]);
            end
        end
    end
endgenerate
`endif


`ifdef GAMEBUB_TDP18
// Vivado cannot infer both write ports of the small JT539 register file.
// One 18 Kb true dual-port block has independent byte enables per port.
`ifdef SYNTHESIS
localparam USE_TDP18 = AW<=10 && SYNFILE_LO=="" && SYNFILE_HI=="" &&
                       !(LATCH0_IN || LATCH0_OUT || LATCH1_IN || LATCH1_OUT);
`else
localparam USE_TDP18 = 0;
`endif
generate if (USE_TDP18) begin : gen_tdp18
    wire [9:0] a0 = addr0, a1 = addr1;
    RAMB18E1 #(
        .RAM_MODE("TDP"), .DOA_REG(0), .DOB_REG(0),
        .READ_WIDTH_A(18), .WRITE_WIDTH_A(18), .WRITE_MODE_A("WRITE_FIRST"),
        .READ_WIDTH_B(18), .WRITE_WIDTH_B(18), .WRITE_MODE_B("WRITE_FIRST")
    ) u_ram (
        .CLKARDCLK(clk0), .ENARDEN(1'b1), .ADDRARDADDR({a0,4'b0}),
        .DIADI(data0), .DIPADIP(2'b0), .WEA(we0), .DOADO(q0),
        .CLKBWRCLK(clk1), .ENBWREN(1'b1), .ADDRBWRADDR({a1,4'b0}),
        .DIBDI(data1), .DIPBDIP(2'b0), .WEBWE({2'b0,we1}), .DOBDO(q1),
        .REGCEAREGCE(1'b0), .REGCEB(1'b0), .RSTRAMARSTRAM(1'b0),
        .RSTRAMB(1'b0), .RSTREGARSTREG(1'b0), .RSTREGB(1'b0)
    );
end else begin : gen_bytes
`endif
jtframe_dual_ram #(
    .DW        ( 8             ),
    .AW        ( AW            ),
    .SIMFILE   ( SIMFILE       ),
    .SIMHEXFILE( SIMHEXFILE_LO ),
    .SIMFILE_BYTE( LO_BYTE     ),
    .SYNFILE   ( SYNFILE_LO    ),
    .SIMFILE_DW( 16            ),
    .LATCH0_IN ( LATCH0_IN     ),
    .LATCH0_OUT( LATCH0_OUT    ),
    .LATCH1_IN ( LATCH1_IN     ),
    .LATCH1_OUT( LATCH1_OUT    )  )
u_lo(
    .clk0       ( clk0              ),
    .clk1       ( clk1              ),
    // Port 0
    .data0      ( data0[7:0]        ),
    .addr0      ( addr0             ),
    .we0        ( we0[0]            ),
    .q0         ( q0[7:0]           ),
    // Port 1
    .data1      ( data1[7:0]        ),
    .addr1      ( addr1             ),
    .we1        ( we1[0]            ),
    .q1         ( q1[7:0]           )
);

jtframe_dual_ram #(
    .DW        ( 8             ),
    .AW        ( AW            ),
    .SIMFILE   ( SIMFILE       ),
    .SIMHEXFILE( SIMHEXFILE_HI ),
    .SIMFILE_BYTE( HI_BYTE     ),
    .SYNFILE   ( SYNFILE_HI    ),
    .SIMFILE_DW( 16            ),
    .LATCH0_IN ( LATCH0_IN     ),
    .LATCH0_OUT( LATCH0_OUT    ),
    .LATCH1_IN ( LATCH1_IN     ),
    .LATCH1_OUT( LATCH1_OUT    )  )
u_hi(
    .clk0       ( clk0              ),
    .clk1       ( clk1              ),
    // Port 0
    .data0      ( data0[15:8]       ),
    .addr0      ( addr0             ),
    .we0        ( we0[1]            ),
    .q0         ( q0[15:8]          ),
    // Port 1
    .data1      ( data1[15:8]       ),
    .addr1      ( addr1             ),
    .we1        ( we1[1]            ),
    .q1         ( q1[15:8]          )
);

`ifdef GAMEBUB_TDP18
end endgenerate
`endif
endmodule
