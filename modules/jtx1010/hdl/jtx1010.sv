/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 14-2-2026 */

module jtx1010(
    input              rst,
    input              clk,
    input              cen, // usually 16MHz

    // CPU interface
    input       [12:0] addr,
    input       [ 7:0] din,
    output      [ 7:0] dout,
    input              we,
    input              cs,

    // ROM interface
    output      [19:0] rom_addr,
    input       [ 7:0] rom_data,
    output             rom_cs,      // rom_ok not needed

    // sound output
    output signed [15:0] left,
    output signed [15:0] right,
    output             sample
);

wire        env_cs = addr>='h80 && !addr[12];
wire        wav_cs = addr[12];
wire        mmr_cs = addr<'h80;
wire        mmr_we = cs && we && mmr_cs;
wire        wav_we = cs && we && wav_cs;
wire        env_we = cs && we && env_cs;
reg  [ 7:0] cfg_din, cpu_wav, cpu_mmr, cpu_env;
wire [ 7:0] cfg;
wire [ 3:0] ch;
wire [ 4:0] st;
wire [15:0] keyon /* verilator public */;
wire [15:0] pcm_l, pcm_r, wav_l, wav_r,mux_l;
wire [ 7:0] cfg_data, wav_data, env_data;
reg  [11:0] wav_addr=0; // not implemented
reg  [11:0] env_addr=0; // not implemented
reg         cfg_we, kon;
wire        up;

`ifdef SIMULATION
wire        mmr_rd = cs && !we && mmr_cs;
wire        wav_rd = cs && !we && wav_cs;
wire        env_rd = cs && !we && env_cs;
reg signed [15:0] sim_sample[0:15] /* verilator public */;
always @(posedge clk) if(cen) begin
    if(&st) sim_sample[ch] = mux_l;
end
`endif

assign dout = wav_cs ? cpu_wav :
              env_cs ? cpu_env : cpu_mmr;

localparam KEYON=0, WAV=1;
wire keyoff;
wire cpu_control = mmr_we && addr[6:0]=={ch,3'd0};
reg  control_dirty = 0;

always_ff @(posedge clk) begin
    if( cen && st==31 ) control_dirty <= 0;
    else if( st==0 && !cen ) control_dirty <= cpu_control;
    else if( cpu_control ) control_dirty <= 1;
end


always_comb begin
    kon     = cfg[WAV] ? cfg[KEYON] & ~keyoff: cfg[KEYON];
    cfg_din ={cfg[7:1],kon};
    cfg_we  = up && st==5'o30 && !kon && !control_dirty && !cpu_control;
end

jtframe_dual_ram #(.AW(7)) u_mmr(
    // Port 0: CPU
    .clk0   ( clk       ),
    .data0  ( din       ),
    .addr0  ( addr[6:0] ),
    .we0    ( mmr_we    ),
    .q0     ( cpu_mmr   ),
    // Port 1
    .clk1   ( clk       ),
    .data1  ( cfg_din   ),
    .addr1  ( {ch,st[2:0]} ),
    .we1    ( cfg_we    ),
    .q1     ( cfg_data  )
);

jtframe_dual_ram #(.AW(12)) u_env(
    // Port 0: CPU
    .clk0   ( clk       ),
    .data0  ( din       ),
    .addr0  ( addr[11:0]),
    .we0    ( env_we    ),
    .q0     ( cpu_env   ),
    // Port 1
    .clk1   ( clk       ),
    .data1  ( 8'd0      ),
    .addr1  ( env_addr  ),
    .we1    ( 1'b0      ),
    .q1     ( env_data  )
);

jtframe_dual_ram #(.AW(12)) u_waves(
    // Port 0: CPU
    .clk0   ( clk       ),
    .data0  ( din       ),
    .addr0  ( addr[11:0]),
    .we0    ( wav_we    ),
    .q0     ( cpu_wav   ),
    // Port 1
    .clk1   ( clk       ),
    .data1  ( 8'd0      ),
    .addr1  ( wav_addr  ),
    .we1    ( 1'b0      ),
    .q1     ( wav_data  )
);

jtx1010_acc u_acc(
    .clk        ( clk       ),
    .cen        ( cen       ),

    .ch         ( ch        ),
    .st         ( st        ),
    .cfg        ( cfg       ),

    .pcm_l      ( pcm_l     ),
    .pcm_r      ( pcm_r     ),
    .wav_l      ( wav_l     ),
    .wav_r      ( wav_r     ),

    .mux_l      ( mux_l     ),  // for debugging
    .snd_l      ( left      ),
    .snd_r      ( right     ),
    .sample     ( sample    )
);

jtx1010_pcm u_pcm_fsm(
    .clk        ( clk       ),
    .cen        ( cen       ),
    .ch         ( ch        ),
    .st         ( st        ),
    .cfg        ( cfg       ),
    .cfg_data   ( cfg_data  ),
    .up         ( up        ),
    .keyon      ( keyon     ),

    // ROM interface
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .rom_cs     ( rom_cs    ),      // rom_ok not needed

    .pcm_l      ( pcm_l     ),
    .pcm_r      ( pcm_r     )
);

jtx1010_wav u_wav_fsm(
    .clk        ( clk       ),
    .cen        ( cen       ),
    .ch         ( ch        ),
    .st         ( st        ),
    .cfg        ( cfg       ),
    .keyon      ( keyon     ),
    .keyoff     ( keyoff    ),
    .cfg_data   ( cfg_data  ),

    .wav_addr   ( wav_addr  ),
    .wav_data   ( wav_data  ),
    .env_addr   ( env_addr  ),
    .env_data   ( env_data  ),

    .wav_l      ( wav_l     ),
    .wav_r      ( wav_r     )
);

endmodule
