/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Namco 06XX: CPU interface to four custom MCUs and NMI generator. See README.md

module jtcus06(
    input             rst,
    input             clk,
    input             cen,      // active edge of the CLOCK pin (64H)
    // CPU side
    input             sel,      // 1: control register, 0: data
    input             we,       // one-clk strobe per CPU write
    input      [ 7:0] din,
    output reg [ 7:0] dout,
    output            nmi_n,
    // custom chip side
    output     [ 3:0] io_n,     // /IO1-/IO4. Bit 0 is chip select 0
    output reg        rw,       // 1: read, 0: write. To the 51XX K3
    output     [ 7:0] wr_data,
    output     [ 3:0] wr,       // write strobes, one per chip select
    input      [ 7:0] rd0, rd1, rd2, rd3  // chip data. 8'hff when a chip does not drive
);

reg  [7:0] ctrl, rdmux;
reg  [5:0] cnt;
reg        st, nmi, stretch;
wire       ctrl_we, data_we, running;

assign ctrl_we = we &  sel;
assign data_we = we & ~sel;
assign running = ctrl[7:5] != 0;
assign nmi_n   = ~nmi;
assign io_n    = ~(ctrl[3:0] & {4{st}});
assign wr      = ctrl[3:0] & {4{data_we & ~ctrl[4]}};
assign wr_data = din;

always @* begin
    rdmux = 8'hff;
    if( ctrl[0] ) rdmux = rdmux & rd0;
    if( ctrl[1] ) rdmux = rdmux & rd1;
    if( ctrl[2] ) rdmux = rdmux & rd2;
    if( ctrl[3] ) rdmux = rdmux & rd3;
    dout = sel ? ctrl : ctrl[4] ? rdmux : 8'd0;
end

always @(posedge clk) begin
    if( rst ) begin
        ctrl    <= 0;
        cnt     <= 0;
        st      <= 0;
        nmi     <= 0;
        stretch <= 0;
        rw      <= 0;
    end else begin
        if( cen && running ) begin
            if( cnt==0 ) begin
                st      <= ~st;
                nmi     <= ~st & ~stretch;
                stretch <= 0;
                if( !st ) rw <= ctrl[4];
                cnt     <= (6'd1 << (ctrl[7:5]-3'd1)) - 6'd1;
            end else begin
                cnt <= cnt - 6'd1;
            end
        end
        if( ctrl_we ) begin
            ctrl <= din;
            cnt  <= 0;
            if( din[7:5]==0 ) begin
                st  <= 0;
                nmi <= 0;
            end else begin
                stretch <= din[4];
                if( din[4] ) nmi <= 0;
            end
        end
    end
end

endmodule
