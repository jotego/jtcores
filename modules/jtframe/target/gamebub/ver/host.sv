// SPDX-License-Identifier: GPL-3.0-or-later
// Replace only the MCU transport. Drive the framework memory map at the
// system-clock end of the QSPI FIFOs, including the HostV0 request handshake.
`timescale 1ns/1ps
`include "jtframe_defs.svh"
module SpiReceiverFifo (
    input wire clock, reset, io_signals_serialClock, io_signals_chipSelect,
    input wire [3:0] io_signals_serialIn,
    output wire [3:0] io_signals_serialOut, io_signals_serialDir,
    output bit [31:0] io_mem_address, io_mem_dataWrite,
    output bit io_mem_enable, io_mem_write,
    input wire [31:0] io_mem_dataRead,
    input wire io_mem_done, io_clockSpi, io_clockSpiLocked,
    output wire io_clockSpiPowerDown, io_debugRequestOverflow, io_debugResponseUnderflow
);
    assign io_signals_serialOut = 0;
    assign io_signals_serialDir = 0;
    assign io_clockSpiPowerDown = 0;
    assign io_debugRequestOverflow = 0;
    assign io_debugResponseUnderflow = 0;

    localparam COMMAND_HOST = 32'hf1001100;
    bit ready, started;
    bit [31:0] result;

    task automatic access(input bit wr, input bit [31:0] addr, data);
        int timeout;
        @(negedge clock);
        io_mem_address = addr;
        io_mem_write = wr;
        io_mem_dataWrite = data;
        io_mem_enable = 1;
        timeout = 2000;
        do begin
            @(posedge clock);
            if (--timeout == 0) $fatal(1, "Host timeout at %x", addr);
        end while (!io_mem_done);
        result = io_mem_dataRead;
        @(negedge clock);
        io_mem_enable = 0;
    endtask

    task automatic command(input int op, arg);
        int timeout;
        access(1, 'hf0000004, arg);
        access(1, 'hf0000000, op);
        access(1, COMMAND_HOST, 8);
        timeout = 1000;
        do begin
            access(0, COMMAND_HOST, 0);
            if (--timeout == 0 || result[0]) $fatal(1, "Host command %x(%x) failed", op, arg);
        end while (!result[1]);
        access(1, COMMAND_HOST, 0);
    endtask

    task automatic download(input string path, input int id, base);
        int fd, len, n;
        bit [31:0] word_in;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "Cannot open %s", path);
        command('h300, id);
        len = 0;
        do begin
            word_in = 0;
            n = $fread(word_in, fd);
            // $fread fills MSB first. HostV0 puts the first byte in D7..0.
            if (n != 0) access(1, base + len, {<<8{word_in}});
            len += n;
            if (n != 0 && (len % 1048576) == 0) begin
                $display("Loaded %0d MiB", len >> 20);
                $fflush();
            end
        end while (n == 4);
        $fclose(fd);
        if (len == 0) $fatal(1, "Empty file %s", path);
        access(1, 'hf0000008, len);
        command('h301, id);
        $display("Loaded %s (%0d bytes)", path, len);
    endtask

    string path;
    bit [31:0] dips;
    initial begin
        #1ms;
        if (!ready) $fatal(1, "Clock, reset or SDRAM initialization timeout");
    end
    initial begin
        @(negedge reset);
        // GetStatus returns 1 while the SDRAM controller initializes.
        do begin
            command(0, 0);
            access(0, 'hf0000000, 0);
        end while (result == 1);
        if (result != 2) $fatal(1, "Unexpected boot state %x", result);
        ready = 1;
        if (!$value$plusargs("rom=%s", path)) $fatal(1, "Missing ROM");
        download(path, 0, 'h10000000);
`ifdef GAMEBUB_NVRAM
        if ($value$plusargs("ram=%s", path))
`ifdef JTFRAME_SDRAM_LARGE
            download(path, 1, 'h16000000);
`else
            download(path, 1, 'h12000000);
`endif
`endif
        if ($value$plusargs("dips=%h", dips)) access(1, 'h1000, dips);
        access(0, 'h1000, 0);
        $display("DIP %08x", result);
        access(1, 'hf1001010, 1); // Core focus
        command('h102, 0);
        command('h100, 0);
        command('h200, 1);
        started = 1;
    end
endmodule
