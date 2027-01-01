/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-10-2017 */

// Generic dual port RAM with clock enable
// parameters:
//      DW      => Data bit width, 8 for byte-based memories
//      AW      => Address bit width, 10 for 1kB
//      SIMFILE => binary file to load during simulation
//      SIMHEXFILE => hexadecimal file to load during simulation
//      SYNFILE => hexadecimal file to load for synthesis
//      LATCHn_IN  => Register port n address, data, cen and we before the RAM.
//                    Adds one clock cycle of latency.
//      LATCHn_OUT => Register port n output data after the RAM. Adds one
//                    clock cycle of latency.

/* verilator lint_off MULTIDRIVEN */

module jtframe_dual_ram #(parameter DW=8, AW=10,
    SIMFILE="", SIMHEXFILE="",
    SIMFILE_BYTE=0, SIMFILE_DW=8,
    SYNFILE="",
    ASCII_BIN=0,  // set to 1 to read the ASCII file as binary
    DUMPFILE="dump.hex",
    LATCH0_IN=0,  // latch: inputs on port 0; adds one clock cycle
    LATCH0_OUT=0, // latch: outputs on port 0; adds one clock cycle
    LATCH1_IN=0,  // latch: inputs on port 1; adds one clock cycle
    LATCH1_OUT=0  // latch: outputs on port 1; adds one clock cycle
)(
    // Port 0
    input   clk0,
    input   [DW-1:0] data0,
    input   [AW-1:0] addr0,
    input   we0,
    output  [DW-1:0] q0,
    // Port 1
    input   clk1,
    input   [DW-1:0] data1,
    input   [AW-1:0] addr1,
    input   we1,
    output  [DW-1:0] q1
    `ifdef JTFRAME_DUAL_RAM_DUMP
    ,input dump
    `endif
);

    jtframe_dual_ram_cen #(
        .DW         ( DW        ),
        .AW         ( AW        ),
        .HOLD_ADDR  ( 0         ),
        .SIMFILE    ( SIMFILE   ),
        .SIMHEXFILE ( SIMHEXFILE),
        .SIMFILE_BYTE( SIMFILE_BYTE ),
        .SIMFILE_DW ( SIMFILE_DW ),
        .SYNFILE    ( SYNFILE   ),
        .ASCII_BIN  ( ASCII_BIN ),
        .DUMPFILE   ( DUMPFILE  ),
        .LATCH0_IN  ( LATCH0_IN ),
        .LATCH0_OUT ( LATCH0_OUT),
        .LATCH1_IN  ( LATCH1_IN ),
        .LATCH1_OUT ( LATCH1_OUT)
    ) u_ram (
        .clk0   ( clk0  ),
        .cen0   ( 1'b1  ),
        .clk1   ( clk1  ),
        .cen1   ( 1'b1  ),
        // Port 0
        .data0  ( data0 ),
        .addr0  ( addr0 ),
        .we0    ( we0   ),
        .q0     ( q0    ),
        // Port 1
        .data1  ( data1 ),
        .addr1  ( addr1 ),
        .we1    ( we1   ),
        .q1     ( q1    )
        `ifdef JTFRAME_DUAL_RAM_DUMP
        ,.dump  ( dump  )
        `endif
    );
endmodule



module jtframe_dual_ram_cen #(parameter DW=8, AW=10,
    SIMFILE="", SIMHEXFILE="",
    SIMFILE_BYTE=0, SIMFILE_DW=8,
    SYNFILE="",
    ASCII_BIN=0,  // set to 1 to read the ASCII file as binary
    DUMPFILE="dump", // do not add an extension to the name
    LATCH0_IN=0,  // latch: inputs on port 0; adds one clock cycle
    LATCH0_OUT=0, // latch: outputs on port 0; adds one clock cycle
    LATCH1_IN=0,  // latch: inputs on port 1; adds one clock cycle
    LATCH1_OUT=0, // latch: outputs on port 1; adds one clock cycle
    HOLD_ADDR=1   // hold the last address while the port is disabled
)(
    input   clk0,
    input   cen0,
    input   clk1,
    input   cen1,
    // Port 0
    input   [DW-1:0] data0,
    input   [AW-1:0] addr0,
    input   we0,
    output [DW-1:0] q0,
    // Port 1
    input   [DW-1:0] data1,
    input   [AW-1:0] addr1,
    input   we1,
    output [DW-1:0] q1
    `ifdef JTFRAME_DUAL_RAM_DUMP
    ,input dump
    `endif
);

`ifdef SIMULATION
localparam SIMULATION=1;
`else
localparam SIMULATION=0;
`endif

`ifdef POCKET
localparam POCKET=1;
`else
localparam POCKET=0;
`endif

// generate
//     if( !SIMULATION && POCKET && AW<13 && DW<=8 ) begin
//             jtframe_pocket_dualram u_pocket_ram(
//                 .address_a( { {AW-13{1'b0}}, addr0} ),
//                 .address_b( { {AW-13{1'b0}}, addr1} ),
//                 .clock_a  ( clk0    ),
//                 .clock_b  ( clk1    ),
//                 .data_a   ( data0   ),
//                 .data_b   ( data1   ),
//                 .enable_a ( cen0    ),
//                 .enable_b ( cen1    ),
//                 .wren_a   ( we0     ),
//                 .wren_b   ( we1     ),
//                 .q_a      ( q0      ),
//                 .q_b      ( q1      )
//             );
//         end else begin
            reg  [DW-1:0] qq0, qq1;
            reg  [DW-1:0] data0_l, data1_l;
            reg  [AW-1:0] addr0_l, addr1_l;
            reg           cen0_l, cen1_l, we0_l, we1_l;
            wire [DW-1:0] data0_m, data1_m;
            wire [AW-1:0] addr0_m, addr1_m;
            wire          cen0_m, cen1_m, we0_m, we1_m;
            reg [DW-1:0] mem[0:(2**AW)-1];

            generate
                if( LATCH0_IN!=0 ) begin : gen_latch0_input
                    always @(posedge clk0) begin
                        data0_l <= data0;
                        addr0_l <= addr0;
                        cen0_l  <= cen0;
                        we0_l   <= we0;
                    end
                    assign data0_m = data0_l;
                    assign addr0_m = addr0_l;
                    assign cen0_m  = cen0_l;
                    assign we0_m   = we0_l;
                end else begin : gen_no_latch0_input
                    assign data0_m = data0;
                    assign addr0_m = addr0;
                    assign cen0_m  = cen0;
                    assign we0_m   = we0;
                end
                if( LATCH1_IN!=0 ) begin : gen_latch1_input
                    always @(posedge clk1) begin
                        data1_l <= data1;
                        addr1_l <= addr1;
                        cen1_l  <= cen1;
                        we1_l   <= we1;
                    end
                    assign data1_m = data1_l;
                    assign addr1_m = addr1_l;
                    assign cen1_m  = cen1_l;
                    assign we1_m   = we1_l;
                end else begin : gen_no_latch1_input
                    assign data1_m = data1;
                    assign addr1_m = addr1;
                    assign cen1_m  = cen1;
                    assign we1_m   = we1;
                end
                if( LATCH0_OUT!=0 ) begin : gen_latch0_output
                    reg [DW-1:0] q0_l;
                    assign q0 = q0_l;
                    always @(posedge clk0) q0_l <= qq0;
                end else begin : gen_no_latch0_output
                    assign q0 = qq0;
                end
                if( LATCH1_OUT!=0 ) begin : gen_latch1_output
                    reg [DW-1:0] q1_l;
                    assign q1 = q1_l;
                    always @(posedge clk1) q1_l <= qq1;
                end else begin : gen_no_latch1_output
                    assign q1 = qq1;
                end
            endgenerate

            // Bypass the address feedback for always-enabled ports so Vivado
            // can infer a true dual-port RAM when both ports write.
            reg  [AW-1:0] ahold0;
            wire [AW-1:0] ard0 = (!HOLD_ADDR || cen0_m) ? addr0_m : ahold0;

            always @(posedge clk0) begin
                if(HOLD_ADDR && cen0_m) ahold0 <= addr0_m;
                if(cen0_m && we0_m) begin
                    mem[ard0] <= data0_m;
                    qq0 <= data0_m;
                end else qq0 <= mem[ard0];
            end

            reg  [AW-1:0] ahold1;
            wire [AW-1:0] ard1 = (!HOLD_ADDR || cen1_m) ? addr1_m : ahold1;

            always @(posedge clk1) begin
                if(HOLD_ADDR && cen1_m) ahold1 <= addr1_m;
                if(cen1_m && we1_m) begin
                    mem[ard1] <= data1_m;
                    qq1 <= data1_m;
                end else qq1 <= mem[ard1];
            end

            /* verilator lint_off WIDTH */
            `ifdef SIMULATION
                // Content dump for simulation debugging
                `ifdef JTFRAME_DUAL_RAM_DUMP
                    integer fdump=0, dumpcnt, fcnt=32'h30303030;
                    reg dumpl;



                    always @(posedge clk1) begin
                        dumpl <= dump;
                        if( dump & ~dumpl ) begin
                            $display("INFO: %m contents dumped to %s", DUMPFILE );
                            fdump=$fopen( {DUMPFILE, "_", fcnt[23:0],".hex"},"w");
                            for( dumpcnt=0; dumpcnt<2**AW; dumpcnt=dumpcnt+1 )
                                $fdisplay(fdump,"%0X", mem[dumpcnt]);
                            $fclose(fdump);
                            // increment fcnt
                            fcnt[7:0] <= fcnt[7:0]==8'h39 ? 8'h30 : fcnt[7:0]+1'd1;
                            if( fcnt[7:0]==8'h39 ) begin
                                fcnt[15-:8] <= fcnt[15-:8]==8'h39 ? 8'h30 : fcnt[15-:8]+1'd1;
                                if( fcnt[15-:8]==8'h39 ) begin
                                    fcnt[23-:8] <= fcnt[23-:8]==8'h39 ? 8'h30 : fcnt[23-:8]+1'd1;
                                end
                            end
                        end
                    end
                `endif

                localparam SIMFILE_BYTES = SIMFILE_DW==32 ? 4 : (SIMFILE_DW==16 ? 2 : 1);
                integer f, readcnt, loadcnt, loadpos;
                reg [7:0] file_data[0:(2**AW)*4-1];
                initial begin
                    if( SIMFILE_DW!=8 && SIMFILE_DW!=16 && SIMFILE_DW!=32 ) begin
                        $display("ERROR: %m invalid SIMFILE_DW=%0d", SIMFILE_DW);
                        $finish;
                    end
                    if( SIMFILE_DW==16 && (SIMFILE_BYTE<0 || SIMFILE_BYTE>1) ) begin
                        $display("ERROR: %m invalid SIMFILE_BYTE=%0d for SIMFILE_DW=16", SIMFILE_BYTE);
                        $finish;
                    end
                    if( SIMFILE_DW==32 && (SIMFILE_BYTE<0 || SIMFILE_BYTE>3) ) begin
                        $display("ERROR: %m invalid SIMFILE_BYTE=%0d for SIMFILE_DW=32", SIMFILE_BYTE);
                        $finish;
                    end
                    if( SIMFILE_DW!=8 && DW!=8 ) begin
                        $display("ERROR: %m partial SIMFILE loading requires DW=8");
                        $finish;
                    end
                    for( f=0; f<2**AW; f=f+1 ) begin
                        mem[f] = 0;
                    end
                    if( SIMFILE != "" ) begin
                        f=$fopen(SIMFILE,"rb");
                        if( f != 0 ) begin
                            if( SIMFILE_DW==8 ) begin
                                readcnt=$fread( mem, f );
                            end else begin
                                readcnt=$fread( file_data, f );
                                loadcnt = 0;
                                for( loadpos=SIMFILE_BYTE; loadpos<readcnt && loadcnt<(2**AW); loadpos=loadpos+SIMFILE_BYTES ) begin
                                    /* verilator lint_off WIDTHTRUNC */
                                    /* verilator lint_off WIDTHEXPAND */
                                    mem[loadcnt] = file_data[loadpos];
                                    /* verilator lint_on WIDTHEXPAND */
                                    /* verilator lint_on WIDTHTRUNC */
                                    loadcnt = loadcnt+1;
                                end
                                if( readcnt%SIMFILE_BYTES != 0 )
                                    $display("WARNING: %m ignored %0d trailing bytes from %s", readcnt%SIMFILE_BYTES, SIMFILE);
                            end
                            $display("-%-12s (%4d bytes) %m",
                                SIMFILE, readcnt);
                            if( SIMFILE_DW==8 ) begin
                                if( readcnt != 2**AW && readcnt!=0)
                                    $display("\tthe memory was not filled by the file data");
                            end else begin
                                if( loadcnt != 2**AW && readcnt!=0)
                                    $display("\tthe memory was not filled by the file data");
                            end
                            $fclose(f);
                        end else begin
                            f=$fopen(SIMFILE,"wb");
                            if( f!=0 ) begin
                                for( readcnt=0; readcnt<(2**AW)-1; readcnt=readcnt+2) begin
                                    $fwrite(f,"%u",32'h0000);
                                end
                                $fclose(f);
                                $display("Blank %s created",SIMFILE);
                            end else begin
                                $display("WARNING: %m cannot open file: %s", SIMFILE);
                            end
                        end
                        end
                    else begin
                        if( SIMHEXFILE != "" ) begin
                            $readmemh(SIMHEXFILE,mem);
                            $display("INFO: Read %14s (hex) for %m", SIMHEXFILE);
                        end else begin
                            if( SYNFILE!= "" ) begin
                                if( ASCII_BIN==1 )
                                    $readmemb(SYNFILE,mem);
                                else
                                    $readmemh(SYNFILE,mem);
                                $display("INFO: Read %14s (hex) for %m", SYNFILE);
                            end else
                                for( readcnt=0; readcnt<2**AW; readcnt=readcnt+1 )
                                    mem[readcnt] = {DW{1'b0}};
                        end
                    end
                end
            `else
                // file for synthesis:
                initial if(SYNFILE!="" ) begin
                    if( ASCII_BIN==1 )
                        $readmemb(SYNFILE,mem);
                    else
                        $readmemh(SYNFILE,mem);
                end
            `endif
//         end
// endgenerate

/* verilator lint_on WIDTH */
endmodule
/* verilator lint_on MULTIDRIVEN */
