/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtbackfi_game(
    `include "jtframe_game_ports.inc"
);

wire [31:0] addr, cpu_data;
wire [ 3:0] sel;
wire        access, write, ack;
wire        valid = addr[31:24] == 0;
wire        rnw = !write;
wire        cpu_wr = access && write && ack;
wire [ 1:0] dsn = ~sel[1:0];
wire [15:0] video_q;
wire        nvram_busy, eeprom_do;
wire [15:0] left_pri_lo, right_pri_lo, left_pri_hi, right_pri_hi;
wire [31:0] left_pri  = {left_pri_hi,left_pri_lo};
wire [31:0] right_pri = {right_pri_hi,right_pri_lo};
wire [ 7:0] ymz_q;
wire        ymz_ready;
reg  [ 2:0] eeprom_serial;
wire [ 7:0] adc_result;
wire        adc_eoc;

wire [1:0] control_select;
wire [3:0] tile_select, row_select;
assign control_select[0] = valid && addr[23:5] == 19'h8000;
assign tile_select[0]    = valid && addr[23:13] == 11'h88;
assign tile_select[1]    = valid && addr[23:13] == 11'h8a;
assign row_select[0]     = valid && addr[23:12] == 12'h120;
assign row_select[1]     = valid && addr[23:12] == 12'h124;
assign control_select[1] = valid && addr[23:5] == 19'h9800;
assign tile_select[2]    = valid && addr[23:13] == 11'ha0;
assign tile_select[3]    = valid && addr[23:13] == 11'ha2;
assign row_select[2]     = valid && addr[23:12] == 12'h150;
assign row_select[3]     = valid && addr[23:12] == 12'h154;
wire   pal_sel           = valid && addr[23:13] == 11'hb0;
wire   work_sel          = valid && addr[23:15] == 9'h2e;
wire   objl_sel          = valid && addr[23:13] == 11'hc2;
wire   objr_sel          = valid && addr[23:13] == 11'hc6;
wire   objl_latch        = cpu_wr && addr[31:2] == 30'h60004;
wire   objr_latch        = cpu_wr && addr[31:2] == 30'h62004;
wire   in0_sel           = valid && addr[23:2] == 22'h64000;
wire   in1_sel           = valid && addr[23:2] == 22'h65000;
wire   ee_sel            = valid && addr[23:2] == 22'h69000;
wire   left_pri_sel      = valid && addr[23:2] == 22'h6a000;
wire   right_pri_sel     = valid && addr[23:2] == 22'h6b000;
wire   irq_ack_sel       = valid && addr[23:2] == 22'h6c000;
wire   ymz_sel           = valid && addr[23:3] == 21'h38000;
wire   adc_read_sel      = valid && addr[23:2] == 22'h79000;
wire   adc_start_sel     = valid && addr[23:3] == 21'h3d000;

wire video_sel = (|control_select) || (|tile_select) || (|row_select);
wire priority_sel = left_pri_sel || right_pri_sel;
wire delay_read = video_sel || pal_sel || work_sel || objl_sel || objr_sel;
wire [31:0] in0 = 32'hfaa2ff00 | {5'd0,adc_eoc,1'b0,eeprom_do,1'b0,!LVBL,1'b0,!LVBL,
                                  dip_test,service,1'b0,coin[0],8'd0,cab_1p[0],joystick1};
wire [31:0] in1 = 32'hfffaff00 | {13'd0,service,1'b0,coin[1],8'd0,cab_1p[1],joystick2};
wire [31:0] cpu_q = work_sel      ? wram_dout :
                    video_sel     ? {16'hffff,video_q} :
                    pal_sel       ? {16'hffff,pal2palcpu_data} :
                    objl_sel      ? {16'hffff,ramobjl2ramobjcpl_data} :
                    objr_sel      ? {16'hffff,ramobjr2ramobjcpr_data} :
                    in0_sel       ? in0 :
                    in1_sel       ? in1 :
                    left_pri_sel  ? left_pri :
                    right_pri_sel ? right_pri :
                    ymz_sel       ? {24'hffffff,ymz_q} :
                    adc_read_sel  ? {24'hffffff,adc_result} :
                    adc_start_sel ? 32'd0 : 32'hffffffff;

assign wram_addr     = addr[14:2];
assign wram_din      = cpu_data;
assign wram_we       = {4{work_sel && cpu_wr}} & sel;
assign palcpu_addr   = addr[12:2];
assign palcpu_dout   = cpu_data[15:0];
assign palcpu_we     = {2{pal_sel && cpu_wr}} & sel[1:0];
assign ramobjcpl_addr = addr[12:2];
assign ramobjcpl_dout = cpu_data[15:0];
assign ramobjcpl_we   = {2{objl_sel && cpu_wr}} & sel[1:0];
assign ramobjcpr_addr = addr[12:2];
assign ramobjcpr_dout = cpu_data[15:0];
assign ramobjcpr_we   = {2{objr_sel && cpu_wr}} & sel[1:0];
assign dip_flip      = 1'b0;
assign debug_view    = 0;

always @(posedge clk) begin
    if (rst) eeprom_serial <= 0;
    else if (cpu_wr && ee_sel && sel[0]) eeprom_serial <= cpu_data[2:0];
end

jtbackfi_adc u_adc(
    .rst         ( rst                         ),
    .clk         ( clk                         ),
    .cen         ( cen_adc                     ),
    .start       ( ack && rnw && adc_start_sel  ),
    .channel     ( addr[2]                     ),
`ifdef MISTER
    .paddle_mode ( 1'b0                        ),
`else
    .paddle_mode ( 1'b1                        ),
`endif
    .axis1       ( joyana_l1[7:0]              ),
    .axis2       ( joyana_l2[7:0]              ),
    .paddle1     ( paddle_0                    ),
    .paddle2     ( paddle_1                    ),
    .result      ( adc_result                  ),
    .eoc         ( adc_eoc                     )
);

`ifdef BACKFI_RIGHT
wire show_right = 1'b1;
`else
wire show_right = status[13];
`endif

`ifdef SIMSCENE
localparam PRI_SIM = "rest.bin";
`else
localparam PRI_SIM = "";
`endif

jtbackfi_priority_mmr #(
    .SIMFILE ( PRI_SIM ),
    .SEEK    ( 32      )
) u_priority_lo(
    .rst        ( rst                    ),
    .clk        ( clk                    ),
    .cs         ( priority_sel && cpu_wr ),
    .addr       ( addr[14]               ),
    .rnw        ( rnw                    ),
    .din        ( cpu_data[15:0]         ),
    .dsn        ( dsn                    ),
    .left       ( left_pri_lo            ),
    .right      ( right_pri_lo           ),
    .ioctl_addr ( 2'd0                   ),
    .ioctl_din  (                        ),
    .debug_bus  ( debug_bus              ),
    .st_dout    (                        )
);

jtbackfi_priority_mmr #(
    .SIMFILE ( PRI_SIM ),
    .SEEK    ( 36      )
) u_priority_hi(
    .rst        ( rst                    ),
    .clk        ( clk                    ),
    .cs         ( priority_sel && cpu_wr ),
    .addr       ( addr[14]               ),
    .rnw        ( rnw                    ),
    .din        ( cpu_data[31:16]        ),
    .dsn        ( ~sel[3:2]              ),
    .left       ( left_pri_hi            ),
    .right      ( right_pri_hi           ),
    .ioctl_addr ( 2'd0                   ),
    .ioctl_din  (                        ),
    .debug_bus  ( debug_bus              ),
    .st_dout    (                        )
);

jtbackfi_main u_main(
    .rst           ( rst || nvram_busy                ),
    .clk           ( clk                              ),
    .cen           ( cen_arm                          ),
    .run           ( dip_pause && !ioctl_ram          ),
    .vblank        ( !LVBL                            ),
    .clr_irq       ( irq_ack_sel && cpu_wr            ),
    .delay_read    ( delay_read                       ),
    .device_ready  ( !ymz_sel || !sel[0] || ymz_ready ),
    .board_data    ( cpu_q                            ),
    .addr          ( addr                             ),
    .data          ( cpu_data                         ),
    .sel           ( sel                              ),
    .access        ( access                           ),
    .write         ( write                            ),
    .ack           ( ack                              ),
    .rom_addr      ( main_addr                        ),
    .rom_cs        ( main_cs                          ),
    .rom_data      ( main_data                        ),
    .rom_ok        ( main_ok                          ),
    .rom_pre_addr  ( main_pre_addr                    ),
    .rom_post_addr ( main_post_addr                   )
);

jtosman_eeprom u_eeprom(
    .rst        ( rst              ),
    .clk        ( clk              ),
    .swap_bytes ( 1'b0             ),
    .sclk       ( eeprom_serial[1] ),
    .sdi        ( eeprom_serial[0] ),
    .scs        ( eeprom_serial[2] ),
    .sdo        ( eeprom_do        ),
    .ioctl_addr ( ioctl_addr       ),
    .ioctl_dout ( ioctl_dout       ),
    .ioctl_wr   ( ioctl_wr         ),
    .ioctl_ram  ( ioctl_ram        ),
    .ioctl_din  ( ioctl_din        ),
    .busy       ( nvram_busy       )
);

jtbackfi_snd u_sound(
    .rst      ( rst                         ),
    .clk      ( clk                         ),
    .cen      ( cen_ymz                     ),
    .cs       ( ymz_sel && access && sel[0] ),
    .rd       ( ack && rnw                  ),
    .wr       ( cpu_wr                      ),
    .addr     ( addr[2]                     ),
    .din      ( cpu_data[7:0]               ),
    .dout     ( ymz_q                       ),
    .ready    ( ymz_ready                   ),
    .rom_cs   ( pcm_cs                      ),
    .rom_addr ( pcm_addr                    ),
    .rom_data ( pcm_data                    ),
    .rom_ok   ( pcm_ok                      ),
    .left     ( snd_left                    ),
    .right    ( snd_right                   ),
    .sample   ( sample                      )
);

jtbackfi_video u_video(
    .rst            ( rst            ),
    .clk            ( clk            ),
    .pxl_cen        ( pxl_cen        ),
    .right          ( show_right     ),
    .cpu_addr       ( addr[12:2]     ),
    .cpu_data       ( cpu_data[15:0] ),
    .dsn            ( dsn            ),
    .cpu_write      ( cpu_wr         ),
    .control_select ( control_select ),
    .tile_select    ( tile_select    ),
    .row_select     ( row_select     ),
    .cpu_q          ( video_q        ),
    .prio_l         ( left_pri       ),
    .prio_r         ( right_pri      ),
    .pal_rd         ( pal_addr       ),
    .pal_data       ( pal_dout       ),
    .objl_latch     ( objl_latch     ),
    .objr_latch     ( objr_latch     ),
    .ramobjl_rd     ( ramobjl_addr   ),
    .ramobjr_rd     ( ramobjr_addr   ),
    .ramobjl_q      ( ramobjl_dout   ),
    .ramobjr_q      ( ramobjr_dout   ),
    .tile1l_cs      ( tile1l_cs      ),
    .tile1l_addr    ( tile1l_addr    ),
    .tile1l_data    ( tile1l_data    ),
    .tile1l_ok      ( tile1l_ok      ),
    .tile1r_cs      ( tile1r_cs      ),
    .tile1r_addr    ( tile1r_addr    ),
    .tile1r_data    ( tile1r_data    ),
    .tile1r_ok      ( tile1r_ok      ),
    .tile2l_cs      ( tile2l_cs      ),
    .tile2l_addr    ( tile2l_addr    ),
    .tile2l_data    ( tile2l_data    ),
    .tile2l_ok      ( tile2l_ok      ),
    .tile2r_cs      ( tile2r_cs      ),
    .tile2r_addr    ( tile2r_addr    ),
    .tile2r_data    ( tile2r_data    ),
    .tile2r_ok      ( tile2r_ok      ),
    .obj_cs         ( obj_cs         ),
    .obj_addr       ( obj_addr       ),
    .obj_data       ( obj_data       ),
    .obj_ok         ( obj_ok         ),
    .LHBL           ( LHBL           ),
    .LVBL           ( LVBL           ),
    .HS             ( HS             ),
    .VS             ( VS             ),
    .red            ( red            ),
    .green          ( green          ),
    .blue           ( blue           )
);

`ifdef BACKFI_BOOT_TRACE
wire frame_done;
integer trace_frame;
reg [19:0] rom_max;
reg [15:0] irq_acks, ymz_writes;
reg [ 5:0] inputs_seen;

jtframe_edge_pulse u_trace_frame(
    .rst   ( rst        ),
    .clk   ( clk        ),
    .cen   ( 1'b1       ),
    .sigin ( !LVBL      ),
    .pulse ( frame_done )
);

always @(posedge clk) begin
    if (rst) begin
        trace_frame <= 0;
        rom_max     <= 0;
        irq_acks    <= 0;
        ymz_writes  <= 0;
        inputs_seen <= 0;
    end else begin
        if (ack && main_cs && addr[19:0] > rom_max) rom_max <= addr[19:0];
        if (cpu_wr && irq_ack_sel) irq_acks <= irq_acks + 16'd1;
        if (cpu_wr && ymz_sel && sel[0]) ymz_writes <= ymz_writes + 16'd1;
        if (ack && rnw && in0_sel)
            inputs_seen <= inputs_seen | ~{in0[5],in0[16],in0[7],in0[4],in0[3:2]};
        if (frame_done) begin
            $display("BACKFI_BOOT frame=%0d rom_max=%05x irq=%0d ymz=%0d inputs=%02x pri=%08x right_pri=%08x scroll=%04x",
                trace_frame,rom_max,irq_acks,ymz_writes,inputs_seen,left_pri,right_pri,u_video.u_tile1.pf1_scrollx);
            trace_frame <= trace_frame + 1;
            inputs_seen <= 0;
        end
    end
end
`endif

endmodule
