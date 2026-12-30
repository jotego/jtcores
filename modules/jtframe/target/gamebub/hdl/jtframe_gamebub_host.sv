// SPDX-License-Identifier: GPL-3.0-or-later
// HostV0 and JTFRAME share the system clock. Files 0/1/2 are ROM, RAM and DIP.
module jtframe_gamebub_host (
    input  wire clk, reset, init, prog_we, game_rst,
    input  wire host_mem_enable, host_mem_write,
    input  wire [31:0] host_mem_address, host_mem_dataWrite,
    output reg  [31:0] host_mem_dataRead,
    output reg  host_mem_done,
    input  wire host_commandHost_request,
    output wire host_commandHost_busy, host_commandHost_done, host_commandHost_error,
    output reg  running, osd_shown, ioctl_rom, ioctl_ram, ioctl_wr,
    output reg  [25:0] ioctl_addr,
    output wire [7:0] ioctl_dout,
    output reg         video_integerScale, video_hdmiNative,
    output reg  [31:0] dipsw
);

localparam CMD = 32'hf0000000, FILE_ID = 32'hf0000004, FILE_SIZE = 32'hf0000008;
localparam HALT = 32'h0101;
localparam DIP = 32'h1000, DIP_TEXT = 32'h14000000;
`ifdef JTFRAME_SDRAM_LARGE
// The upper 32 MiB of the ROM occupies the usual EEPROM window.
wire rom_window = host_mem_address[31:26] == 6'h04;
wire ram_window = host_mem_address[31:25] == 7'h0b;
`else
wire rom_window = host_mem_address[31:25] == 7'h08;
wire ram_window = host_mem_address[31:25] == 7'h09;
`endif
// User setting at 0x1004. 0 = aspect corrected, 1 = integer fit.
localparam SCALING = 32'h1004;
localparam HDMI_TIMING = 32'h1008;
localparam IDLE = 0, BUSY = 1, DONE = 2, ERROR = 3;
reg [1:0] state;
reg [31:0] command, arg, data;
reg configured, transfer, loading_dip;
wire loading = ioctl_rom || ioctl_ram || loading_dip;
reg [1:0] delay_count;
wire [2:0] status = init ? 3'd1 : !configured ? 3'd2 : running ? 3'd4 : 3'd3;
assign host_commandHost_busy  = state == BUSY;
assign host_commandHost_done  = state == DONE;
assign host_commandHost_error = state == ERROR;
assign ioctl_dout = data[7:0];

// jtframe mra writes 2, 4, 6 or 8 ASCII hex digits, MSB first.
// The host sends the first character in bits 7:0. Commit only complete,
// valid files on FileWriteEnd, when the byte count becomes available.
function automatic [4:0] hex_digit(input [7:0] ch);
    if (ch >= "0" && ch <= "9") hex_digit = {1'b1, ch[3:0]};
    else if ((ch >= "a" && ch <= "f") || (ch >= "A" && ch <= "F"))
        hex_digit = {1'b1, ch[3:0] + 4'd9};
    else hex_digit = 0;
endfunction

wire [4:0] h0 = hex_digit(host_mem_dataWrite[ 7: 0]);
wire [4:0] h1 = hex_digit(host_mem_dataWrite[15: 8]);
wire [4:0] h2 = hex_digit(host_mem_dataWrite[23:16]);
wire [4:0] h3 = hex_digit(host_mem_dataWrite[31:24]);
wire [15:0] dip_word = {h0[3:0], h1[3:0], h2[3:0], h3[3:0]};
wire [1:0] dip_ok = {h2[4] & h3[4], h0[4] & h1[4]};
reg [31:0] dip_value, file_size;
reg [3:0] dip_valid;

always @(posedge clk) begin
    ioctl_wr <= 0;
    host_mem_done <= 0;
    if (reset) begin
        state <= IDLE;
        configured <= 0;
        running <= 0;
        osd_shown <= 0;
        ioctl_rom <= 0;
        ioctl_ram <= 0;
        loading_dip <= 0;
        file_size <= 0;
        transfer <= 0;
        ioctl_addr <= 0;
        command <= 0;
        arg <= 0;
        dipsw <= `GAMEBUB_DIP;
        video_integerScale <= 0;
        video_hdmiNative <= 0;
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
                    FILE_SIZE: file_size <= host_mem_dataWrite;
                    DIP: dipsw <= host_mem_dataWrite;
                    SCALING: video_integerScale <= host_mem_dataWrite[0];
`ifdef GAMEBUB_HDMI_NATIVE
                    HDMI_TIMING: video_hdmiNative <= host_mem_dataWrite[0];
`endif
                    DIP_TEXT: if (loading_dip) begin
                        dip_value[31:16] <= dip_word;
                        dip_valid[1:0] <= dip_ok;
                    end
                    DIP_TEXT+4: if (loading_dip) begin
                        dip_value[15:0] <= dip_word;
                        dip_valid[3:2] <= dip_ok;
                    end
                    default: if ((ioctl_rom && rom_window) || (ioctl_ram && ram_window)) begin
                        host_mem_done <= 0;
                        ioctl_addr <= {ioctl_rom && host_mem_address[25], host_mem_address[24:2], 2'b00};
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
                    SCALING: host_mem_dataRead <= {31'd0, video_integerScale};
                    HDMI_TIMING: host_mem_dataRead <= {31'd0, video_hdmiNative};
                    default: host_mem_dataRead <= 0;
                endcase
            end
        end

        // Hold the result until the MCU drops request.
        case (state)
            IDLE: if (host_commandHost_request) state <= BUSY;
            // Halt requests reset through jtframe_board. Acknowledge only
            // after its synchronizer has actually stopped the game.
            BUSY: if (command == HALT && !game_rst) begin
                running <= 0;
            end else if (!transfer && !prog_we) begin
                state <= DONE;
                command <= 0;
                case (command)
                    16'h0000: command <= {29'd0, status};
                    16'h0100: if (configured && !ioctl_rom && !ioctl_ram) running <= 1;
                              else state <= ERROR;
                    HALT: running <= 0;
                    16'h0102: if (!loading) begin
                        configured <= 1;
                        running <= 0;
                    end else state <= ERROR;
                    16'h0200: osd_shown <= !arg[0]; // NotifyFocus: 1 when the game has focus
                    16'h0300: if (running || init || loading) state <= ERROR;
                              else if (arg == 0) ioctl_rom <= 1;
`ifdef GAMEBUB_NVRAM
                              else if (arg == 1) ioctl_ram <= 1;
`endif
                              else if (arg == 2) begin
                                  loading_dip <= 1;
                                  dip_valid <= 0;
                                  file_size <= 0;
                              end
                              else state <= ERROR;
                    16'h0301: if (arg == 0 && ioctl_rom) ioctl_rom <= 0;
                              else if (arg == 1 && ioctl_ram) ioctl_ram <= 0;
                              else if (arg == 2 && loading_dip) begin
                                  loading_dip <= 0;
                                  // The last word can contain just two digits.
                                  if (file_size == 2 && dip_valid[0] && ~|dip_valid[3:2])
                                      dipsw <= {24'hffffff, dip_value[31:24]};
                                  else if (file_size == 4 && dip_valid == 4'b0011)
                                      dipsw <= {16'hffff, dip_value[31:16]};
                                  else if (file_size == 6 && &dip_valid[2:0])
                                      dipsw <= {8'hff, dip_value[31:8]};
                                  else if (file_size == 8 && &dip_valid)
                                      dipsw <= dip_value;
                                  else state <= ERROR;
                              end
                              else state <= ERROR;
                    default: state <= ERROR;
                endcase
            end
            default: if (!host_commandHost_request) state <= IDLE;
        endcase
    end
end
endmodule
