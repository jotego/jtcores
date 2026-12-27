`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam HEADER=64;

reg         clk=0, clk48=0, rst=1;
reg         ioctl_rom=0, ioctl_wr=0, key_we=0, with_score=0;
reg  [26:0] ioctl_addr;
reg  [ 7:0] ioctl_dout;
wire [22:0] prog_addr;
wire [15:0] prog_data, score_din, score_dout, cpu_dout;
wire [11:1] score_addr, score_cpu_addr;
wire [ 1:0] score_we;
wire        prom_we, sdram_we, qsound_we, header, score_present;
wire [21:1] cpu_rom_addr;
wire [17:1] cpu_ram_addr;
wire        cpu_rom_cs, cpu_ram_cs, cpu_rnw;
reg  [15:0] cpu_rom_data;
reg         result, boundary;
integer firmware_bytes=0, score_bytes=0;
integer j;
reg  [ 7:0] firmware [0:8191];

always #5 clk=~clk;
always #10 clk48=~clk48;

jtframe_dwnld #(
    .SDRAMW        ( 24 ),
    .HEADER        ( HEADER ),
    .BALUT         ( 1 ),
    .BALUT_LEN     ( 5 ),
    .BALUT_MAP     ( 1 ),
    .BALUT_REVERSE ( 1 ),
    .BALUT_PROM    ( 8'b00011000 ),
    .LUTSH         ( 10 )
) u_dwnld(
    .clk        ( clk        ),
    .ioctl_rom  ( ioctl_rom  ),
    .ioctl_addr ( ioctl_addr ),
    .ioctl_wr   ( ioctl_wr   ),
    .ioctl_dout ( ioctl_dout ),
    .prog_addr  ( prog_addr  ),
    .prog_data  ( prog_data  ),
    .prog_we    ( sdram_we   ),
    .prog_mask  (            ),
    .prog_rd    (            ),
    .prog_ba    (            ),
    .gfx4_en    ( 1'b0       ),
    .gfx8_en    ( 1'b0       ),
    .gfx16_en   ( 1'b0       ),
    .gfx16b_en  ( 1'b0       ),
    .gfx16c_en  ( 1'b0       ),
    .sdram_ack  ( 1'b1       ),
    .prom_we    ( prom_we    ),
    .header     ( header     )
);

jtcps2_scoreprom uut(
    .clk            ( clk             ),
    .header         ( header          ),
    .ioctl_wr       ( ioctl_wr        ),
    .ioctl_addr     ( ioctl_addr[5:0]  ),
    .ioctl_dout     ( ioctl_dout      ),
    .prom_we        ( prom_we         ),
    .prog_addr      ( prog_addr[15:0] ),
    .prog_data      ( prog_data[7:0]  ),
    .qsound_prog_we ( qsound_we       ),
    .score_cpu_addr ( score_cpu_addr  ),
    .score_addr     ( score_addr      ),
    .score_din      ( score_din       ),
    .score_we       ( score_we        ),
    .score_present  ( score_present   )
);

jtframe_ram16 #(.AW(11)) u_prom(
    .clk  ( clk        ),
    .addr ( score_addr ),
    .data ( score_din  ),
    .we   ( score_we   ),
    .q    ( score_dout )
);

jtcps2_main u_main(
    .rst           ( rst            ),
    .clk           ( clk48          ),
    .clk_rom       ( clk            ),
    .LVBL          ( 1'b0           ),
    .LHBL          ( 1'b0           ),
    .prog_din      ( 8'hff          ),
    .key_we        ( key_we         ),
    .busreq        ( 1'b0           ),
    .RnW           ( cpu_rnw        ),
    .cpu_dout      ( cpu_dout       ),
    .addr          ( cpu_ram_addr   ),
    .ram_cs        ( cpu_ram_cs     ),
    .ram_data      ( 16'h0000       ),
    .ram_ok        ( 1'b1           ),
    .rom_cs        ( cpu_rom_cs     ),
    .rom_addr      ( cpu_rom_addr   ),
    .rom_data      ( cpu_rom_data   ),
    .rom_ok        ( cpu_rom_cs     ),
    .score_present ( score_present  ),
    .score_data    ( score_dout     ),
    .score_cpu_addr( score_cpu_addr  ),
    .dip_pause     ( 1'b1           ),
    .main2qs_busakn( 1'b1           ),
    .main2qs_waitn ( 1'b1           )
);

// Unencrypted synthetic 68000 program. The stock case reads the closed window
// as open bus. The score case jumps into the BRAM to execute its routine.
always @* begin
    case({cpu_rom_addr,1'b0})
        22'h000000: cpu_rom_data=16'h00ff; // SSP
        22'h000002: cpu_rom_data=16'h8000;
        22'h000004: cpu_rom_data=16'h0000; // PC
        22'h000006: cpu_rom_data=16'h0100;
        22'h000100: cpu_rom_data=with_score ? 16'h4ef9 : 16'h3039;
        22'h000102: cpu_rom_data=16'h0050;
        22'h000104: cpu_rom_data=16'h0000;
        22'h000106: cpu_rom_data=16'h33c0; // move.w d0,$ff0000
        22'h000108: cpu_rom_data=16'h00ff;
        22'h00010a: cpu_rom_data=16'h0000;
        default:    cpu_rom_data=16'h60fe; // bra.s *
    endcase
end

function [15:0] score_word(input [11:1] address);
    case({address,1'b0})
        12'h000: score_word=16'h702a; // moveq #42,d0
        12'h002: score_word=16'h33c0; // move.w d0,$ff0000
        12'h004: score_word=16'h00ff;
        12'h006: score_word=16'h0000;
        12'h008: score_word=16'h3039; // move.w $500ffe,d0
        12'h00a: score_word=16'h0050;
        12'h00c: score_word=16'h0ffe;
        12'h00e: score_word=16'h33c0; // move.w d0,$ff0002
        12'h010: score_word=16'h00ff;
        12'h012: score_word=16'h0002;
        12'hffe: score_word=16'h1234;
        default: score_word=16'h60fe;
    endcase
endfunction

function [7:0] firmware_byte(input [12:0] address);
    firmware_byte=address[7:0] ^ {3'b101,address[12:8]};
endfunction

always @(posedge clk) begin
    if(qsound_we) begin
        firmware[prog_addr[12:0]] <= prog_data[7:0];
        firmware_bytes <= firmware_bytes+1;
    end
    if(|score_we) score_bytes <= score_bytes+1;
    assert_msg(!(qsound_we && |score_we), "PROM write must select a single destination");
    assert_msg(!sdram_we, "PROM write must not go to SDRAM");
end

always @(posedge clk48) begin
    if(rst) begin
        result   <= 0;
        boundary <= 0;
    end else begin
        if(!u_main.DTACKn && u_main.score_cs) begin
            assert_msg(u_main.score_ready, "BRAM data must be ready before DTACK");
            assert_msg(u_main.cpu_din===score_word(score_cpu_addr), "acknowledged BRAM read byte order");
        end
        if(cpu_ram_cs && !cpu_rnw && !u_main.DTACKn) begin
            case(cpu_ram_addr)
                0: begin
                    assert_msg(cpu_dout===(with_score ? 16'h002a : 16'hffff), "CPU result");
                    result <= 1;
                end
                1: begin
                    assert_msg(cpu_dout===16'h1234, "CPU read from the end of the PROM");
                    boundary <= 1;
                end
                default: ;
            endcase
        end
    end
end

task send(input [26:0] address, input [7:0] data);
    @(negedge clk);
    ioctl_addr = address;
    ioctl_dout = data;
    ioctl_wr   = 1;
endtask

task offset(input [26:0] address, input [15:0] word);
    send(address, word[7:0]);
    send(address+1'b1, word[15:8]);
endtask

task drain;
    @(negedge clk);
    ioctl_wr = 0;
    repeat (4) @(negedge clk);
endtask

task download(input [26:0] firmware_start, input scores);
    reg [15:0] word;
    begin
        @(negedge clk48);
        rst = 1;
        with_score = scores;
        ioctl_rom = 1;
        firmware_bytes = 0;
        score_bytes = 0;
        offset(0, 16'h0800);
        offset(2, 16'h0900);
        offset(4, 16'h1000);
        offset(6, firmware_start[25:10]);
        offset(8, scores ? firmware_start[25:10]+16'd8 : 16'hffff);
        drain();
        assert_msg(!score_present, "stale score PROM enabled in new header");
        for(j=0;j<8192;j=j+1)
            send(HEADER+firmware_start+j, firmware_byte(j[12:0]));
        if(scores) begin
            for(j=0;j<4095;j=j+1) begin
                word=score_word(j[11:1]);
                send(HEADER+firmware_start+8192+j, j[0] ? word[7:0] : word[15:8]);
            end
            drain();
            assert_msg(!score_present, "partial score ROM enabled");
            send(HEADER+firmware_start+8192+j, 8'h34);
        end
        drain();
        ioctl_rom = 0;
        assert_msg(firmware_bytes==8192, "QSound firmware write count");
        assert_msg(score_bytes==(scores ? 4096 : 0), "score PROM write count");
        for(j=0;j<8192;j=j+1)
            assert_msg(firmware[(firmware_start+j)&8191]===firmware_byte(j[12:0]), "QSound firmware changed");
        assert_msg(score_present===scores, "score ROM presence");
        @(negedge clk48);
        rst = 0;
        wait(result && (!scores || boundary));
        @(negedge clk48);
    end
endtask

initial begin
    // Synthetic FF key disables CPS2 decryption for the reset and test ROM.
    repeat(20) begin
        @(negedge clk);
        key_we=1;
        @(negedge clk);
        key_we=0;
    end
    download(27'h17ff000, 1); // QSound crosses the low-16-bit download offset wrap
    download(27'h17fe000, 0); // stock ROM reload after the variant
    pass();
end

initial begin
    #1000000;
    fail("timeout");
end

endmodule
