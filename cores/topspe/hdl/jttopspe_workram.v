/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_workram(
    input      [15:1] cpu_addr,
    input      [15:0] cpu_din,
    input      [ 1:0] cpu_we,
    output     [15:0] cpu_dout,

    output     [15:2] ram_addr,
    output     [31:0] ram_din,
    output     [ 3:0] ram_we,
    input      [31:0] ram_dout
);

wire raster = cpu_addr[15:10] == 6'd0;
wire upper  = raster ? cpu_addr[9] : cpu_addr[1];

assign ram_addr = raster ? {6'd0, cpu_addr[8:1]} : cpu_addr[15:2];
assign ram_din  = {2{cpu_din}};
assign ram_we   = upper ? {cpu_we, 2'b00} : {2'b00, cpu_we};
assign cpu_dout = upper ? ram_dout[31:16] : ram_dout[15:0];

endmodule
