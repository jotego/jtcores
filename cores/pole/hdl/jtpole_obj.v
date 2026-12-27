/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Sprites (motion objects), sheets 13B, 14A, 14B and 15A. See doc/video.md

module jtpole_obj #(parameter
    BUDGET = 0      // 768 models the 12M ticks of one PCB line
)(
    input             rst,
    input             clk,
    input             pxl_cen,
    input             LHBL,

    input      [ 8:0] hcol,     // column at the colour mixer input
    input      [ 7:0] vrender,  // line after vdump: the one drawn now

    output reg [11:1] ram_addr,
    input      [15:0] ram_data,

    // BRAM ROMs, data one clk after the address
    output     [11:0] zoom_addr,
    input      [ 7:0] zoom_data,

    output     [13:1] obj_addr,
    input      [15:0] obj_data,
    output     [15:1] objbig_addr,
    input      [15:0] objbig_data,

    output     [ 9:0] opal_addr,
    input      [ 3:0] opal_data,

    output     [ 3:0] pxl,
    output reg [ 7:0] overruns
);

localparam [3:0] IDLE=0, RD_Y=1, RD_S0=2, MATCH=3, RD_X=4, RD_S1=5,
                 ZOOM=6, DRAW=7, NEXT=8;

wire [15:0] rom_data;
reg  [ 9:0] xx, ticks;
wire [ 8:0] idx;
reg  [ 8:0] posy;
wire [ 7:0] lo, hi;
reg  [ 7:0] vlat;
reg  [ 6:0] code;
reg  [ 5:0] n, sizex, sizey, color, t;
wire [ 4:0] col;
reg  [ 4:0] line;
reg  [ 3:0] st;
wire [ 3:0] pen;
wire [ 1:0] pix;
reg         big, flip, phase, wt, rate_clr, lhbl_l, cen_l;
wire        rom_ok, z_n, lb_we, rate_cen, drawing, visible, swap, spent, lb_rd;

assign swap        = lhbl_l & ~LHBL;
assign idx         = { 1'b0, vlat } + posy;
assign zoom_addr   = { idx[5:0], sizey };
assign col         = { big & t[5], t[4:1] } ^ { flip & big, {4{flip}} };
assign obj_addr    = { code, line[3:0], col[3:2] };
assign objbig_addr = { code, line, col[4:2] };
assign drawing     = st==DRAW;
assign visible     = xx[9:8]==0;
assign rom_data    = big ? objbig_data : obj_data;
// wt: the BRAM reads the new address, data in the next clk
assign rom_ok      = !wt || !visible;
assign pix         = col[1:0];
assign lo          = rom_data[ 7:0] << pix;
assign hi          = rom_data[15:8] << pix;
assign pen         = { lo[7], lo[3], hi[7], hi[3] };
assign opal_addr   = { color, pen };
assign rate_cen    = drawing & phase;
assign lb_we       = rate_cen & visible;
assign spent       = BUDGET!=0 && ticks==BUDGET[9:0];
// one clk after pxl_cen, when hcol holds the new column
assign lb_rd       = cen_l & ~hcol[8];

always @* begin
    case( st )
        RD_Y:    ram_addr = { 4'b0111, n, 1'b0 };
        RD_S0:   ram_addr = { 4'b1111, n, 1'b0 };
        RD_X:    ram_addr = { 4'b0111, n, 1'b1 };
        default: ram_addr = { 4'b1111, n, 1'b1 };
    endcase
end

`ifdef SIMULATION
integer sim_ovr=0, sim_fovr=0, sim_bad=0, sim_frame=0;
final $display("jtpole_obj: %0d unfinished visible lines in %0d frames (of %0d)", sim_ovr, sim_bad, sim_frame);
`endif

// control
always @(posedge clk) begin
    if( rst ) begin
        st       <= IDLE;
        n        <= 0;
        phase    <= 0;
        wt       <= 0;
        rate_clr <= 0;
        lhbl_l   <= 0;
        overruns <= 0;
    end else begin
        lhbl_l   <= LHBL;
        rate_clr <= 0;
        wt       <= 0;
        if( swap ) begin
            n       <= 0;
            st      <= RD_Y;
            phase   <= 0;
            // the line drawn until now is vlat+1
            if( st!=IDLE && vlat>=8'd15 && vlat<8'd239 && overruns!=8'hff )
                overruns <= overruns + 8'd1;
`ifdef SIMULATION
            if( st!=IDLE && vlat>=8'd15 && vlat<8'd239 ) begin
                if( sim_ovr<20 ) $display("jtpole_obj: line %0d not finished (entry %0d)", vlat+8'd1, n);
                sim_ovr = sim_ovr + 1;
                sim_fovr = sim_fovr + 1;
            end
            if( vlat==8'd14 ) begin // before the first visible line: report the frame
                if( sim_fovr!=0 ) begin
                    sim_bad = sim_bad + 1;
                    if( sim_bad<=50 || sim_bad%100==0 )
                        $display("jtpole_obj: frame %0d: %0d unfinished lines (%0d frames with overruns, %0d lines in total)",
                            sim_frame, sim_fovr, sim_bad, sim_ovr);
                end
                sim_fovr = 0;
                sim_frame = sim_frame + 1;
            end
`endif
        end else case( st )
            RD_Y:  st <= RD_S0;
            RD_S0: st <= MATCH;
            MATCH: st <= RD_X;
            RD_X:  st <= idx[8:6]!=0 || idx[5:0] > sizey ? NEXT : RD_S1;
            // zoom_addr is stable since RD_X: zoom_data is valid in ZOOM
            RD_S1: st <= ZOOM;
            ZOOM: begin
                phase    <= 0;
                wt       <= 1;
                rate_clr <= 1;
                st       <= DRAW;
            end
            DRAW: begin
                if( spent ) begin
                    st <= IDLE;
                end else if( !phase ) begin
                    if( rom_ok ) phase <= 1;
                end else begin
                    phase <= 0;
                    if( (big && t==63) || (!big && t==31) ) st <= NEXT;
                    // a new ROM word every four source pixels
                    if( t[2:0]==7 ) wt <= 1;
                end
            end
            NEXT: begin
                n  <= n + 6'd1;
                st <= n==63 ? IDLE : RD_Y;
            end
            default: st <= IDLE;
        endcase
    end
end

// data
always @(posedge clk) begin
    cen_l <= pxl_cen;
    if( swap ) begin
        vlat  <= vrender;
        ticks <= 0;
    end
    case( st )
        RD_S0: posy <= ram_data[8:0];
        MATCH: { big, sizey, flip, code } <= { ram_data[15], ram_data[13:8], ram_data[7:0] };
        RD_S1: xx <= ram_data[9:0] - 10'h3c;
        ZOOM: begin
            sizex <= ram_data[13:8];
            color <= ram_data[5:0];
            line  <= big ? zoom_data[4:0] : { 1'b0, zoom_data[4:1] };
            t     <= 0;
        end
        DRAW: if( rate_cen ) begin
            if( !z_n ) xx <= xx + 10'd1;
            t     <= t + 6'd1;
            ticks <= ticks + 10'd1;
        end
        default:;
    endcase
end

`ifdef SIMULATION
// margin: clk from the swap to the end of the scan, worst visible line
integer busy=0, worst=0;
always @(posedge clk) begin
    if( swap ) busy <= 0;
    else if( st!=IDLE ) busy <= busy+1;
    if( swap && vlat>=8'd15 && vlat<8'd239 && busy>worst ) begin
        worst <= busy;
        $display("jtpole_obj: worst line %0d, %0d clk (%0d %%)", vlat, busy, busy*100/3072);
    end
end
`endif

jt7497 u_rate(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( rate_cen  ),
    .clr        ( rate_clr  ),
    .en_n       ( 1'b0      ),
    .strb_n     ( 1'b0      ),
    .unity      ( 1'b1      ),
    .rate       ( sizex     ),
    .z_n        ( z_n       ),
    .y          (           ),
    .en_o_n     (           ),
    .cnt        (           )
);

// the display side reads one column per pixel and blanks it to 15
jtframe_obj_buffer #(
    .DW         ( 4         ),
    .AW         ( 8         )
) u_buffer(
    .clk        ( clk       ),
    .LHBL       ( LHBL      ),
    .flip       ( 1'b0      ),
    // drawing
    .wr_data    ( opal_data ),
    .wr_addr    ( xx[7:0]   ),
    .we         ( lb_we     ),
    // display
    .rd_addr    ( hcol[7:0] ),
    .rd         ( lb_rd     ),
    .rd_data    ( pxl       )
);

endmodule
