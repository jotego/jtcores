/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_main(
    input             rst,
    input             clk,
    input             cpu_cen,
    input             run,
    input             video_slot,
    input             irq_sample,
    input      [ 8:0] v,
    input             lhbl,
    input             lvbl,
    input             vs,

    input      [23:1] cpu_addr,
    input      [15:0] cpu_dout,
    input      [ 1:0] dsn,
    input             asn,
    input             rnw,
    input      [ 2:0] fc,
    output reg [15:0] cpu_din,
    output            dtackn,
    output     [ 2:0] ipln,
    output            board_rst,

    output            main_cs,
    input      [15:0] main_data,
    input             main_ok,
    output     [ 1:0] ram_we,
    input      [15:0] ram_dout,
    output     [ 1:0] pf_we,
    input      [15:0] pf_dout,
    output     [ 1:0] anmo_we,
    input      [15:0] anmo_dout,
    output     [ 1:0] pal_we,
    input      [15:0] pal_dout,
    output            nvram_we,
    input      [ 7:0] nvram_dout,

    input      [ 4:0] paddle1,
    input      [ 4:0] paddle2,
    input      [ 1:0] start,
    input             service,
    input             test_dip,
    output reg [ 9:0] hscroll,
    output reg [ 8:0] vscroll,
    output reg        vscroll_hold,
    output reg [ 7:0] slip,
    output reg [ 4:0] intensity,

    output     [ 7:0] sound_command,
    output            sound_write,
    output            sound_read,
    output            sound_reset,
    input      [ 7:0] sound_reply,
    input             sound_busy,
    input             sound_irq
);

wire [23:1] a = cpu_addr;
wire cycle = !asn && !(&dsn) && !(&fc);
wire io    = cycle && a[23] && a[17];
wire video = cycle && a[23] && a[22] && !a[17];
wire ram_cs   = io && a[15:14] == 2'b11;
wire eeprom   = io && a[15:13] == 3'b101;
wire pf_cs     = video && a[16:15] == 2'b00;
wire anmo_cs   = video && a[16:15] == 2'b01;
wire pal_cs    = video && a[16:15] == 2'b10;
wire video_ram = pf_cs || anmo_cs;
wire io_cs     = io && a[15:13] == 3'b100;
wire controls  = io_cs && a[12:11] == 2'b01;
wire inputs    = io_cs && a[12:11] == 2'b10;
wire audio_rd  = io_cs && a[12:11] == 2'b11;

reg        ready, eeprom_enable, written, sound_read_q;
reg [ 2:0] wait_count;
reg [ 3:0] watchdog;
reg        vs_q, scan_irq;
reg [ 8:0] intline;

wire write_cycle = !rnw && !board_rst;
wire commit      = cycle && ready && write_cycle && !written;
wire low_write   = commit && !dsn[0];
wire reg_write   = low_write && io_cs && a[12:11] == 2'b00;
wire watchdog_clr = reg_write && a[10:8] == 3'd0;
wire irq_ack      = reg_write && a[10:6] == 5'b01111;

assign board_rst   = rst || watchdog[3];
assign main_cs     = cycle && !a[23] && rnw && !board_rst;
assign dtackn      = !ready || !cycle;
assign ipln        = {1'b1, !sound_irq, !scan_irq};
assign ram_we      = commit && ram_cs ? ~dsn : 2'b00;
assign pf_we       = {2{commit && pf_cs}};
assign anmo_we     = {2{commit && anmo_cs}};
assign pal_we      = {2{low_write && pal_cs}};
assign nvram_we    = low_write && eeprom && eeprom_enable;
assign sound_command = cpu_dout[7:0];
assign sound_write = reg_write && a[10:8] == 3'd1;
assign sound_read  = ready && audio_rd && rnw && !dsn[0] && !sound_read_q;
assign sound_reset = board_rst || (reg_write && a[10:8] == 3'd4);

always @* begin
    cpu_din = 16'hffff;
    case (1'b1)
        main_cs:  cpu_din = main_data;
        ram_cs:   cpu_din = ram_dout;
        eeprom:   cpu_din = {8'hff, nvram_dout};
        pf_cs:    cpu_din = pf_dout;
        anmo_cs:  cpu_din = anmo_dout;
        pal_cs:   cpu_din = pal_dout;
        controls: cpu_din = {6'b111111, start[1] & paddle2[0],
                   start[0] & paddle1[0], paddle1[4:1], paddle2[4:1]};
        inputs:   cpu_din = {lhbl, lvbl, !sound_busy, service && test_dip, 12'hfff};
        audio_rd: cpu_din = {8'hff, sound_reply};
        default: ;
    endcase
end

always @(posedge clk) begin
    vs_q <= vs;
    if (rst || watchdog_clr) watchdog <= 0;
    else if ((run || watchdog[3]) && vs && !vs_q)
        watchdog <= watchdog == 4'd9 ? 4'd0 : watchdog + 4'd1;

    if (board_rst || !cycle) begin
        ready        <= 0;
        wait_count   <= 0;
        written      <= 0;
        sound_read_q <= 0;
    end else begin
        if (cpu_cen && !video_ram && !ready && wait_count != 3'd4)
            wait_count <= wait_count + 3'd1;
        if (video_ram ? video_slot :
            wait_count >= (eeprom ? 3'd4 : 3'd1) && (!main_cs || main_ok))
            ready <= 1;
        if (commit)     written      <= 1;
        if (sound_read) sound_read_q <= 1;
    end

    if (board_rst) begin
        eeprom_enable <= 0;
        hscroll       <= 0;
        vscroll       <= 0;
        vscroll_hold  <= 0;
        slip          <= 0;
        intensity     <= 0;
        intline       <= 0;
        scan_irq      <= 0;
    end else begin
        if (low_write) eeprom_enable <= reg_write && a[10:8] == 3'd5;
        if (irq_ack) scan_irq <= 0;
        else if (irq_sample && v == intline) scan_irq <= 1;

        if (reg_write) begin
            case (a[10:6])
                5'b01100: intensity <= cpu_dout[4:0];
                5'b01101: intline   <= cpu_dout[8:0];
                5'b01110: slip      <= cpu_dout[7:0];
                default: ;
            endcase
            case (a[10:8])
                3'd6: hscroll <= cpu_dout[15:6];
                3'd7: begin
                    vscroll      <= cpu_dout[14:6];
                    vscroll_hold <= cpu_dout[0];
                end
                default: ;
            endcase
        end
    end
end

endmodule
