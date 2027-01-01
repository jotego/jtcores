/* SPDX-FileCopyrightText: 2027 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 01-01-2027 */

module jtwizdfi_objsnap(
    input             rst, clk, start, publish,
    output            busy,
    output reg [ 9:0] ram_addr,
    input      [15:0] ram_data,
    input      [ 7:0] video_slot,
    output     [47:0] video_data
);

reg        start_l, reading, reply, ready, bank, valid;
reg [ 9:0] reply_addr;
reg [31:0] words;
wire [47:0] entry;
wire request = start && !start_l;
wire write_slot = reply && reply_addr[1:0]==2'd2;
wire last_slot = &reply_addr[9:2];

assign busy = reading || reply;
assign video_data = valid ? entry : 48'h0000_0000_0180;

always @(posedge clk) begin
    if( rst ) begin
        start_l    <= 0;
        reading    <= 0;
        reply      <= 0;
        ready      <= 0;
        bank       <= 0;
        valid      <= 0;
        ram_addr   <= 0;
        reply_addr <= 0;
        words      <= 0;
    end else begin
        start_l    <= start;
        reply      <= reading && !request;
        reply_addr <= ram_addr;
        if( request ) begin
            reading  <= 1;
            ram_addr <= 0;
            ready    <= 0;
        end else begin
            if( reading ) begin
                if( ram_addr[1:0]==2'd2 ) begin
                    ram_addr <= {ram_addr[9:2]+1'b1, 2'b00};
                    reading  <= !(&ram_addr[9:2]);
                end else ram_addr <= ram_addr + 1'b1;
            end
            if( reply ) begin
                case( reply_addr[1:0] )
                    2'd0: words[15: 0] <= ram_data;
                    2'd1: words[31:16] <= ram_data;
                    2'd2: if( last_slot ) ready <= 1;
                    default:;
                endcase
            end
            if( publish && ready ) begin
                bank  <= ~bank;
                valid <= 1;
                ready <= 0;
            end
        end
    end
end

jtframe_rpwp_ram #(
    .DW ( 48 ),
    .AW ( 9  )
) u_snapshot(
    .clk     ( clk                      ),
    .rd_addr ( {bank, video_slot}       ),
    .dout    ( entry                    ),
    .wr_addr ( {~bank, reply_addr[9:2]} ),
    .din     ( {ram_data, words}        ),
    .we      ( write_slot               )
);

endmodule
