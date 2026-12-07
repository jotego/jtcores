/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

module jtcps2_scoreprom(
    input         clk,
    input         header,
    input         ioctl_wr,
    input  [ 5:0] ioctl_addr,
    input  [ 7:0] ioctl_dout,

    input         prom_we,
    input  [15:0] prog_addr,
    input  [ 7:0] prog_data,
    output        qsound_prog_we,

    input  [11:1] score_cpu_addr,
    output [11:1] score_addr,
    output [15:0] score_din,
    output [ 1:0] score_we,
    output reg    score_present=0
);

wire [15:0] score_offset;
reg  [15:0] score_start = 16'hffff;
wire        score_prog;

// Header bytes 8 and 9 contain the optional start in units of 1 KiB.
// The two contiguous PROMs use only 12 KiB, so subtraction modulo 64 KiB
// distinguishes their writes even in a download larger than 64 KiB.
assign score_offset   = prog_addr - {score_start[5:0],10'b0};
assign score_prog     = prom_we && score_start!=16'hffff && score_offset[15:12]==0;
assign qsound_prog_we = prom_we && !score_prog;
assign score_addr     = score_prog ? score_offset[11:1] : score_cpu_addr;
assign score_din      = {2{prog_data}};
assign score_we       = score_prog ? (score_offset[0] ? 2'b01 : 2'b10) : 2'b00;

always @(posedge clk) begin
    if(header && ioctl_wr) begin
        case(ioctl_addr)
            6'd0: score_present    <= 0;
            6'd8: score_start[7:0]  <= ioctl_dout;
            6'd9: score_start[15:8] <= ioctl_dout;
            default: ;
        endcase
    end else if(score_prog && (&score_offset[11:0])) begin
        score_present <= 1;
    end
end

endmodule
