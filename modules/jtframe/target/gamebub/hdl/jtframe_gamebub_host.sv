// SPDX-License-Identifier: GPL-3.0-or-later
// HostV0 and JTFRAME share the system clock. File 0 is ROM, optional file 1 restores NVRAM.
module jtframe_gamebub_host (
    input  wire clk, reset, init, prog_we,
    input  wire host_mem_enable, host_mem_write,
    input  wire [31:0] host_mem_address, host_mem_dataWrite,
    output reg  [31:0] host_mem_dataRead,
    output reg  host_mem_done,
    input  wire host_commandHost_request,
    output wire host_commandHost_busy, host_commandHost_done, host_commandHost_error,
    output reg  running, ioctl_rom, ioctl_ram, ioctl_wr,
    output reg  [25:0] ioctl_addr,
    output wire [7:0] ioctl_dout,
    output reg  [31:0] dipsw
);

localparam CMD = 32'hf0000000, FILE_ID = 32'hf0000004, DIP = 32'h1000;
localparam IDLE = 0, BUSY = 1, DONE = 2, ERROR = 3;
reg [1:0] state;
reg [31:0] command, arg, data;
reg configured, transfer;
reg [1:0] delay_count;
wire [2:0] status = init ? 3'd1 : !configured ? 3'd2 : running ? 3'd4 : 3'd3;
assign host_commandHost_busy  = state == BUSY;
assign host_commandHost_done  = state == DONE;
assign host_commandHost_error = state == ERROR;
assign ioctl_dout = data[7:0];

always @(posedge clk) begin
    ioctl_wr <= 0;
    host_mem_done <= 0;
    if (reset) begin
        state <= IDLE;
        configured <= 0;
        running <= 0;
        ioctl_rom <= 0;
        ioctl_ram <= 0;
        transfer <= 0;
        ioctl_addr <= 0;
        command <= 0;
        arg <= 0;
        dipsw <= `GAMEBUB_DIP;
        host_mem_dataRead <= 0;
    end else begin
        // Allow the registered IOCTL strobe to propagate through jtframe_dwnld
        // before testing prog_we. Header/PROM bytes need no SDRAM ack.
        if (transfer) begin
            if (delay_count != 0)
                delay_count <= delay_count - 1'b1;
            else if (!prog_we) begin
                if (ioctl_addr[1:0] == 3) begin
                    host_mem_done <= 1;
                    transfer <= 0;
                end else begin
                    ioctl_addr <= ioctl_addr + 1'b1;
                    data <= data >> 8;
                    ioctl_wr <= 1;
                    delay_count <= 3;
                end
            end
        end else if (host_mem_enable && !host_mem_done) begin
            host_mem_done <= 1;
            if (host_mem_write) begin
                case (host_mem_address)
                    CMD: command <= host_mem_dataWrite;
                    FILE_ID: arg <= host_mem_dataWrite;
                    DIP: dipsw <= host_mem_dataWrite;
                    default: if ((ioctl_rom && host_mem_address[31:25] == 7'h08) ||
                                 (ioctl_ram && host_mem_address[31:25] == 7'h09)) begin
                        host_mem_done <= 0;
                        ioctl_addr <= {1'b0, host_mem_address[24:2], 2'b00};
                        data <= host_mem_dataWrite;
                        transfer <= 1;
                        ioctl_wr <= 1;
                        delay_count <= 3;
                    end
                endcase
            end else begin
                case (host_mem_address)
                    CMD: host_mem_dataRead <= command;
                    FILE_ID: host_mem_dataRead <= arg;
                    DIP: host_mem_dataRead <= dipsw;
                    default: host_mem_dataRead <= 0;
                endcase
            end
        end

        // Hold the result until the MCU drops request.
        case (state)
            IDLE: if (host_commandHost_request) state <= BUSY;
            BUSY: if (!transfer && !prog_we) begin
                state <= DONE;
                command <= 0;
                case (command)
                    16'h0000: command <= {29'd0, status};
                    16'h0100: if (configured && !ioctl_rom && !ioctl_ram) running <= 1;
                              else state <= ERROR;
                    16'h0101: running <= 0;
                    16'h0102: if (!ioctl_rom && !ioctl_ram) begin
                        configured <= 1;
                        running <= 0;
                    end else state <= ERROR;
                    16'h0200: ; // Focus notification
                    16'h0300: if (running || init || ioctl_rom || ioctl_ram) state <= ERROR;
                              else if (arg == 0) ioctl_rom <= 1;
`ifdef GAMEBUB_NVRAM
                              else if (arg == 1) ioctl_ram <= 1;
`endif
                              else state <= ERROR;
                    16'h0301: if (arg == 0 && ioctl_rom) ioctl_rom <= 0;
                              else if (arg == 1 && ioctl_ram) ioctl_ram <= 0;
                              else state <= ERROR;
                    default: state <= ERROR;
                endcase
            end
            default: if (!host_commandHost_request) state <= IDLE;
        endcase
    end
end
endmodule
