/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 29-3-2025 */

module jtnnjema_header(
    input            clk,
                     header, prog_we,
    
    output reg       m4_en=0,
    output reg       dangar=0,
    input      [2:0] prog_addr,
    input      [7:0] prog_data
);

always @(posedge clk) begin
    if( header && prog_addr[2:0]==0 && prog_we )
        m4_en <= prog_data[0];
    if( header && prog_addr[2:0]==0 && prog_we )
        dangar <= prog_data[1];
end

endmodule
