`ifdef JTFRAME_SRAM
    output    [16:0]  sram_addr,
    output    [15:0]  sram_din,
    input     [15:0]  sram_dout,
    output            sram_wen,
    output    [ 1:0]  sram_dsn,
    input             sram_ok,
`endif
`ifdef JTFRAME_SDRAM_XL
    input   [26:0]  ioctl_addr,
`else
    input   [25:0]  ioctl_addr,
`endif
    input   [ 7:0]  ioctl_dout,
    input           ioctl_wr,
    input           ioctl_rom,
    input           ioctl_ram,
`ifdef JTFRAME_MR_NVRAM_AUTOSAVE
    output          nvram_upload_req,
`endif
    `ifdef JTFRAME_IOCTL_RD
        output   [ 7:0] ioctl_din,
    `endif
    output          dwnld_busy,
    input   [15:0]  data_read,
    input           ioctl_cart,
    `ifdef JTFRAME_SDRAM_XL
        output [23:0]
    `elsif JTFRAME_SDRAM_LARGE
        output [22:0]
    `else
        output [21:0]
    `endif
        ba0_addr, ba1_addr, ba2_addr, ba3_addr,
`ifdef JTFRAME_SDRAM_CACHE
    `ifdef JTFRAME_SDRAM_XL
        output [23:0]
    `elsif JTFRAME_SDRAM_LARGE
        output [22:0]
    `else
        output [21:0]
    `endif
        burst_addr,
    output [ 1:0] burst_ba,
    output         burst_rd, burst_wr,
`endif
    output [ 3:0] ba_rd, ba_wr,
    input  [ 3:0] ba_dst, ba_dok, ba_rdy, ba_ack,
    output [15:0] ba0_din, ba1_din, ba2_din, ba3_din,
`ifdef JTFRAME_SDRAM_CACHE
    input          burst_dst, burst_dok, burst_rdy, burst_ack,
    output [15:0] burst_din,
`endif
    output [ 1:0] ba0_dsn, ba1_dsn, ba2_dsn, ba3_dsn,
    output [15:0]  prog_data,
    input          prog_rdy, prog_ack, prog_dst, prog_dok,
    output [ 1:0]  prog_ba,
    output          prog_we,
    output          prog_rd,
    output  [ 1:0]  prog_mask,
    `ifdef JTFRAME_SDRAM_XL
        output [23:0]
    `elsif JTFRAME_SDRAM_LARGE
        output [22:0] `else output [21:0]
    `endif
                    prog_addr,  // no comma here, end of port list
    // Sound output
`ifndef JTFRAME_STEREO
    output  signed [15:0] snd,
`else
    output  signed [15:0] snd_left, snd_right,
`endif
    output  [ 5:0]  snd_vu,
    output          snd_peak,
    output          sample
