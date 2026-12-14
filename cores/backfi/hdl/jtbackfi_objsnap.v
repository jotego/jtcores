/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 14-12-2026 */

module jtbackfi_objsnap(
    input             clk, rst, latch, publish,
    output     [10:0] live_addr,
    input      [15:0] live_data,
    input      [ 8:0] render_slot,
    output     [47:0] render_data,
    output reg        valid
);

reg        latch_l, copying, reply, ready, bank;
reg [10:0] copy_addr, reply_addr;
reg [31:0] words;
wire start = latch && !latch_l;
wire write_slot = reply && reply_addr[1:0]==2'd2;

assign live_addr = copy_addr;

always @(posedge clk) begin
    if( rst ) begin
        latch_l    <= 0;
        copying    <= 0;
        reply      <= 0;
        ready      <= 0;
        bank       <= 0;
        valid      <= 0;
        copy_addr  <= 0;
        reply_addr <= 0;
        words      <= 0;
    end else begin
        latch_l    <= latch;
        reply      <= copying && !start;
        reply_addr <= copy_addr;
        if( start ) begin
            ready     <= 0;
            copying   <= 1;
            copy_addr <= 0;
        end else begin
            if( copying ) begin
                copy_addr <= copy_addr[1:0]==2'd2 ? {copy_addr[10:2]+1'b1, 2'b00} : copy_addr+1'b1;
                if( copy_addr==11'h7fe ) copying <= 0;
            end
            if( reply ) begin
                case( reply_addr[1:0] )
                    2'd0: words[15: 0] <= live_data;
                    2'd1: words[31:16] <= live_data;
                    2'd2: if( reply_addr[10:2]==9'h1ff ) ready <= 1;
                    default:;
                endcase
            end
            if( ready && publish ) begin
                bank  <= ~bank;
                ready <= 0;
                valid <= 1;
            end
        end
    end
end

jtframe_rpwp_ram #(
    .DW ( 48 ),
    .AW ( 10 )
) u_snapshot(
    .clk     ( clk                       ),
    .rd_addr ( {bank, render_slot}       ),
    .dout    ( render_data               ),
    .wr_addr ( {~bank, reply_addr[10:2]} ),
    .din     ( {live_data, words}        ),
    .we      ( write_slot                )
);

endmodule
