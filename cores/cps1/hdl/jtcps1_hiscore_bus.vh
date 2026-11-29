/* SPDX-License-Identifier: GPL-3.0-or-later */

`ifdef CPS_HISCORE
wire        hs_enabled, hs_req, hs_cs, hs_we;
wire [ 7:0] hs_dout, eeprom_dout;
wire [15:1] hs_addr;
wire [15:0] hs_data;
wire        eeprom_io = ioctl_ram && (!hs_enabled || ioctl_addr<128);
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg         hs_req_meta, hs_req_cpu, hs_ack_meta, hs_ack;
reg         hs_owner;

// The DMA owns its grant until it drops its request. Once the score
// engine owns the bus, a new DMA request waits for the same CPU grant.
always @(posedge clk48) begin
    hs_req_meta <= hs_req;
    hs_req_cpu <= hs_req_meta;
    if(rst || !hs_req_cpu) hs_owner <= 0;
    else if(!busack_cpu && (!busreq || turbo)) hs_owner <= 1;
end

always @(posedge clk) begin
    hs_ack_meta <= hs_owner && busack_cpu;
    hs_ack <= hs_ack_meta;
end

assign {ram_we, ram_din, ram_dsn} = hs_cs ? {hs_we, hs_data, 2'b00} : {~main_rnw, main_dout, dsn};
assign ioctl_din = hs_enabled && ioctl_addr>=128 ? hs_dout : eeprom_dout;
wire busreq_cpu = hs_owner || (busreq && !turbo);
assign busack = (busack_cpu && !hs_owner) || turbo;

jtcps1_hiscore #(
`ifdef CPS15
    .PROFILE(2)
`else
    .PROFILE(1)
`endif
) u_hiscore(
    .clk(clk), .rst(rst96), .rom(nvram_rom), .frame(!LVBL), .running(dip_pause),
    .header(header), .ioctl_ram(ioctl_ram), .ioctl_wr(ioctl_wr),
    .ioctl_addr({1'b0,ioctl_addr[25:0]}), .ioctl_dout(ioctl_dout), .ioctl_din(hs_dout),
    .enabled(hs_enabled), .upload_req(nvram_upload_req),
    .busreq(hs_req), .busack(hs_ack), .ram_cs(hs_cs), .ram_we(hs_we),
    .ram_addr(hs_addr), .ram_din(hs_data), .ram_data(ram_data), .ram_ok(ram_ok)
);
`else
assign {ram_we, ram_din, ram_dsn} = {~main_rnw, main_dout, dsn};
wire busreq_cpu = busreq & ~turbo;
assign busack = busack_cpu | turbo;
wire       eeprom_io = ioctl_ram;
wire [7:0] eeprom_dout;
assign ioctl_din = eeprom_dout;
`endif
