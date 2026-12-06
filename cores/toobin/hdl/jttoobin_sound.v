/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-12-2026 */

module jttoobin_sound(
    input                   rst,
    input                   clk,
    input                   run,
    input       [ 1:0]      snd_en,
    input       [ 3:0]      coin,
    input                   test_n,

    input       [ 7:0]      command_data,
    input                   command_write,
    input                   reply_read,
    input                   sound_reset,
    output reg  [ 7:0]      reply_data,
    output reg              command_pending,
    output reg              reply_pending,

    output      [15:0]      rom_addr,
    output                  rom_cs,
    input       [ 7:0]      rom_data,
    input                   rom_ok,

    output signed [15:0]    snd,
    output                  sample
);

wire [15:0] addr;
wire [ 7:0] cpu_in, cpu_out, ram_data, ym_data, pokey_data;
wire [ 1:0] rom_bank;
wire        rnw, rom_n, yam_n, rest_n, rest_sel, ram_n, swr_n, srd_n;
wire        ym_cen, ym_half, ym_irq_n, ct1, ct2;

reg         phi2;
reg  [ 3:0] reset_ticks;
reg  [ 7:0] command_latch;
reg  [ 1:0] bank;
reg         ym_reset_n;
reg  [ 2:0] ym_volume;
reg  [ 1:0] pokey_volume;
reg  [ 9:0] irq_div;
reg  [ 3:0] irq_count;
reg         timed_irq;

wire cpu_reset = |reset_ticks;
wire phase_step = ym_cen && (run || cpu_reset || phi2) &&
                  (!phi2 || cpu_reset || !rom_cs || rom_ok);
wire bus_done = phase_step && phi2 && !cpu_reset;
wire io = !rest_n && srd_n && !addr[10];
wire [2:0] io_select = {addr[9],addr[2:1]};
// The 6502 model needs read data before Phi2 rises.
wire io_read      = rest_sel && !addr[10];
wire read_command = io_read && io_select == 3'd1;
wire read_inputs  = io_read && io_select == 3'd2;
wire ack_irq      = io && io_select == 3'd3;
wire write_reply  = io && io_select == 3'd5;
wire write_io     = io && io_select == 3'd6;
wire write_mix    = io && io_select == 3'd7;
wire pokey_cs     = rest_sel && addr[10];

wire [7:0] inputs_data = {!test_n, command_pending, reply_pending, 1'b0, ~coin};

wire signed [15:0] ym_left, ym_right;
wire signed [ 5:0] pokey_sample;
wire signed [16:0] ym_mono = {ym_left[15],ym_left} + {ym_right[15],ym_right};
wire signed [20:0] ym_scaled = ym_mono * $signed({1'b0,ym_volume});
wire signed [ 8:0] pokey_scaled = pokey_sample * $signed({1'b0,pokey_volume});
wire signed [15:0] pokey_full = {pokey_scaled[8],pokey_scaled,6'b0};

assign rom_addr = {addr[15:14],rom_bank,addr[11:0]};
assign rom_cs = !rom_n && !cpu_reset;

assign cpu_in = !rnw         ? 8'hff        :
                !rom_n       ? rom_data     :
                !ram_n       ? ram_data     :
                !yam_n       ? ym_data      :
                pokey_cs     ? pokey_data   :
                read_command ? command_latch :
                read_inputs  ? inputs_data  :
                8'hff;

assign snd = (snd_en[0] ? {ym_scaled[20],ym_scaled[20:6]} : 16'sd0) +
             (snd_en[1] && (ct1 || ct2) ?
                 ((ct1 && ct2) ? pokey_full : pokey_full >>> 1) : 16'sd0);

always @(posedge clk) begin
    if (rst) phi2 <= 0;
    else if (phase_step) phi2 <= !phi2;

    if (sound_reset || rst) reset_ticks <= 4'd15;
    else if (ym_cen && cpu_reset) reset_ticks <= reset_ticks - 4'd1;

    if (sound_reset || rst) begin
        command_latch   <= 0;
        command_pending <= 0;
        reply_data      <= 0;
        reply_pending   <= 0;
    end else begin
        if (bus_done && rnw && read_command) command_pending <= 0;
        if (command_write) begin
            command_latch   <= command_data;
            command_pending <= 1;
        end
        if (reply_read) reply_pending <= 0;
        if (bus_done && !rnw && write_reply) begin
            reply_data    <= cpu_out;
            reply_pending <= 1;
        end
    end

    if (rst) begin
        bank         <= 0;
        ym_reset_n   <= 0;
        ym_volume    <= 0;
        pokey_volume <= 0;
    end else if (bus_done && !rnw) begin
        if (write_io) begin
            bank       <= cpu_out[7:6];
            ym_reset_n <= cpu_out[0];
        end
        if (write_mix) begin
            ym_volume    <= cpu_out[3:1];
            pokey_volume <= cpu_out[5:4];
        end
    end

    if (rst) begin
        irq_div   <= 0;
        irq_count <= 0;
        timed_irq <= 0;
    end else begin
        if (ym_cen) irq_div <= irq_div + 10'd1;
        if (bus_done && rnw && ack_irq) timed_irq <= 0;
        else if (ym_cen && (&irq_div) && !timed_irq) begin
            if (irq_count == 4'd13) begin
                irq_count <= 0;
                timed_irq <= 1;
            end else irq_count <= irq_count + 4'd1;
        end
    end
end

jtframe_frac_cen #(
    .W  ( 2  ),
    .WC ( 12 )
) u_cen(
    .rst  ( rst              ),
    .clk  ( clk              ),
    .n    ( 12'd105          ),
    .m    ( 12'd2816         ),
    .cen  ( {ym_half,ym_cen} ),
    .cenb (                  )
);

jttoobin_jsa_decode u_decode(
    .addr     ( addr     ),
    .bank     ( bank     ),
    .rnw      ( rnw      ),
    .phi2     ( phi2     ),
    .rom_n    ( rom_n    ),
    .yam_n    ( yam_n    ),
    .rest_n   ( rest_n   ),
    .rest_sel ( rest_sel ),
    .ram_n    ( ram_n    ),
    .rom_bank ( rom_bank ),
    .swr_n    ( swr_n    ),
    .srd_n    ( srd_n    )
);

chip_6502 u_cpu(
    .clk  ( clk                    ),
    .phi  ( phi2                   ),
    .res  ( !cpu_reset             ),
    .so   ( 1'b1                   ),
    .rdy  ( 1'b1                   ),
    .nmi  ( !command_pending       ),
    .irq  ( ym_irq_n && !timed_irq ),
    .dbi  ( cpu_in                 ),
    .dbo  ( cpu_out                ),
    .rw   ( rnw                    ),
    .sync (                        ),
    .ab   ( addr                   )
);

jtframe_ram #(
    .AW ( 13 )
) u_ram(
    .clk  ( clk                          ),
    .cen  ( 1'b1                         ),
    .addr ( addr[12:0]                   ),
    .data ( cpu_out                      ),
    .we   ( !ram_n && !swr_n && bus_done ),
    .q    ( ram_data                     )
);

jt51 u_ym(
    .rst    ( !ym_reset_n || rst ),
    .clk    ( clk                ),
    .cen    ( ym_cen             ),
    .cen_p1 ( ym_half            ),
    .cs_n   ( yam_n              ),
    .wr_n   ( swr_n || !bus_done ),
    .a0     ( addr[0]            ),
    .din    ( cpu_out            ),
    .dout   ( ym_data            ),
    .ct1    ( ct1                ),
    .ct2    ( ct2                ),
    .irq_n  ( ym_irq_n           ),
    .sample ( sample             ),
    .left   ( ym_left            ),
    .right  ( ym_right           ),
    .xleft  (                    ),
    .xright (                    )
);

POKEY u_pokey(
    .ADDR      ( addr[3:0]    ),
    .DIN       ( cpu_out      ),
    .DOUT      ( pokey_data   ),
    .DOUT_OE_L (              ),
    .RW_L      ( rnw          ),
    .CS        ( pokey_cs     ),
    .CS_L      ( 1'b0         ),
    .AUDIO_OUT ( pokey_sample ),
    .PIN       ( 8'h00        ),
    .ENA       ( bus_done     ),
    .CLK       ( clk          )
);

endmodule
