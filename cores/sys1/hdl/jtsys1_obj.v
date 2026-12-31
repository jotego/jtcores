/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// System 1/2 sprites: 315-5012 (sequencer) + 315-5011 (comparator/counter)
// Modelled after the die-level HDL of both chips (ika-musume's ASIC_reverse)
// See doc/README.md for the chip behaviour
//
// 32 sprites, 16 bytes each in sprite RAM (16-bit words on the PCB):
//  0     top                  4,5  row stride
//  1     bottom               6,7  start address. Bit 15 mirrors horizontally
//  2,3   X (9 bits), bank in bits 7,6,5 of byte 3 (bit 5 for 256 kB ROMs)
//  A,B   running ROM pointer, written by the chips
//
// All timing is counted in 5 MHz cycles (cen5), like the chips:
// - Line pass (lines 00-DF): one cycle per sprite to read word 0. A sprite
//   is hit when top <= V < bottom. A hit takes four more cycles: word 1
//   (X, bank), word 2 (stride), word 5 (pointer) and the write of
//   pointer+stride back to word 5. Then the sprite is drawn from the new
//   pointer, one pixel per cycle (one ROM byte every two cycles), until
//   colour F. The DMA runs until sprite 31 is done. It is not stopped at
//   the end of the line: it continues in the next line (new V, new line
//   buffer) and that line does not start a new pass
// - Frame pass (line 103, /1LINE): five cycles per sprite, word 3 is
//   copied to word 5
// - Word 0 with a top of F0-FF (IC103) ends the DMA (OBJEND)
// - A CPU access to the sprite RAM resets the sequencer and ends the DMA
//
// The engine runs on a virtual 5 MHz time line: it may lag the real time
// while it waits for the SDRAM, but it never runs ahead of it. Line starts
// and CPU accesses are queued and applied at their real time positions.
// The line buffers are swapped when the engine reaches the line start
//
// Each ROM byte has two 4-bit pixels, each pixel is two dots wide in the
// 512-dot grid. Colour 0 is transparent. The sprite number is the palette.
// Later sprites are drawn on top. When a sprite pixel lands on another
// sprite pixel, the collision bit for that pair is set.
//
// The double line buffer is split in even and odd dots, so the two dots of
// a pixel are checked and drawn in one read-modify-write cycle
//
// Flip: the PCB counters count down, so the sprite chip sees DF-V and the
// line buffer is read backwards. Here the buffers reverse the write address
// (jtframe_obj_buffer flip input). Reversing the 512-dot line swaps even and
// odd dots, so the two buffers swap their write addresses
module jtsys1_obj(
    input             rst,
    input             clk,
    input             cen5,
    input             flip,
    input             sys1,      // System 1: no X offset
    input       [8:0] vdump,
    input       [8:0] hdump,     // 512-dot grid
    input             hvis,
    input             pxl_cen,
    input             cpu_acc,   // CPU access to the sprite RAM (/OBJ)

    output reg [10:0] ord_addr,
    input       [7:0] ord_data,
    output reg  [7:0] ord_din,
    output reg        ord_we,

    output reg [17:2] rom_addr,
    output reg        rom_cs,
    input      [31:0] rom_data,
    input             rom_ok,

    // sprite collision, CPU side
    input       [9:0] col_addr,
    input             col_clr,     // clear one bit
    input             col_sumclr,  // clear the summary bit
    output            col_dout,
    output reg        col_sum,

    output reg  [8:0] pxl         // { sprite number, colour }
);

localparam [8:0] XOFFSET = 9'd14; // MAME's sprxoffset for System 2 (0 for System 1)

localparam [2:0] IDLE=0, CMP=1, HIT=2, DRAW=3, FRM=4;

reg  [31:0] colacc, cfl_acc, dat0, dat1, cpu_mask;
reg  [17:2] tag0, tag1;
reg  [15:0] cnt;
reg  [63:0] obj_hist;
reg  [ 8:0] xpos, credit, ev_cnt, ev_v;
reg  [ 7:0] vc, top, b4, b5, b10, wa_e, wa_o;
reg  [ 4:0] n, cfl_n;
reg  [ 3:0] rcnt, col;
reg  [ 1:0] st_cnt;
reg  [ 2:0] st, hc, rd_dly;
reg  [ 1:0] sub, settle, cfl_st, cpu_st;
reg  [ 2:0] bank;
reg         dma, restart, k, cnt_ok, any_col, cfl_go,
            ev_pend, ev_cpu, obj_done, swap_n, cmt, st_pend, wb_skip, px0, lost,
            vld0, vld1, mru, fslot, pxl_cen_l, rd_odd, cpu_we;
wire [31:0] dword, crow_eng, crow_new, crow_cpu;
wire [17:2] dtag, ptag;
wire [ 8:0] old_e, old_o, rd_e, rd_o, old_we, old_wo;
wire [ 7:0] dbyte, ad_e, ad_o;
wire [ 3:0] nib;
wire        hit0, hit1, dhit, phit, ev_now, obj_now, obj_e, st_now, can_cmt, inzone, objend,
            line_end, end_ign, end_late,
            we_pair, edge_dot, we_e, we_o, crow_we;
reg         xclip;

assign ev_now   = ev_pend && ev_cnt==0;
assign st_now   = st_pend && st_cnt==0 && credit!=0; // after the H=1C1 sample
// /OBJ at the end of the last cycle done by the engine
assign obj_e    = credit!=0 && credit<=64 && obj_hist[credit[5:0]-6'd1];
assign obj_now  = obj_e && !obj_done && st!=IDLE && !ev_now && !st_now;
assign can_cmt  = credit!=0 && !ev_now && !obj_now && !st_now;
// DMAEND at the end of H=1C0 is ignored (the PAL sets /DMA ON again) and
// at the end of H=1C1 it cancels the line pass
assign end_ign  = st_pend && st_cnt==2;
assign end_late = st_pend && st_cnt==1;
assign line_end = cen5 && hvis && hdump[8:1]==8'hff; // H=0FF, V changes next
assign inzone   = top <= vc && vc < ord_data;
assign objend   = &top[7:4];                  // IC103 LS20: RO4-RO7
assign dtag     = { bank, cnt[14:2] };
assign ptag     = { bank, cnt[15] ? cnt[14:2]-13'd1 : cnt[14:2]+13'd1 };
assign hit0     = vld0 && tag0==dtag;
assign hit1     = vld1 && tag1==dtag;
assign dhit     = hit0 | hit1;
assign phit     = (vld0 && tag0==ptag) || (vld1 && tag1==ptag);
assign dword    = hit1 ? dat1 : dat0;
assign dbyte    = dword[ cnt[1:0]*8 +: 8 ];
assign nib      = (k ^ cnt[15]) ? dbyte[3:0] : dbyte[7:4];
assign we_pair  = st==DRAW && sub==2 && can_cmt && !xclip;
assign edge_dot = xpos==9'h1ff; // dot 512 does not exist
// buffer addresses and previous data for the wa_e/wa_o dots
assign ad_e     = flip ? wa_o : wa_e;
assign ad_o     = flip ? wa_e : wa_o;
assign old_we   = flip ? old_o : old_e;
assign old_wo   = flip ? old_e : old_o;
assign we_e     = we_pair & (flip | ~edge_dot);
assign we_o     = we_pair & (~flip | ~edge_dot);
assign crow_new = crow_eng | cfl_acc;
assign crow_we  = cfl_st==2;
assign col_dout = crow_cpu[col_addr[4:0]];

// Virtual 5 MHz cycles completed by the engine
always @* begin
    cmt = 0;
    if( can_cmt ) case( st )
        IDLE: cmt = 1;
        CMP:  cmt = rcnt==2;
        HIT:  cmt = hc!=4 && (hc!=3 || rcnt==7);
        FRM:  cmt = hc!=5 && (hc!=0 || rcnt>=2) && (hc!=4 || rcnt==3);
        DRAW: cmt = sub==2 || (sub==0 && dhit && cnt_ok && (nib==4'hf || nib==0));
        default:;
    endcase
end

// Real time: one credit per 5 MHz cycle. Line starts are queued with the
// number of virtual cycles the engine still has to run. /OBJ is sampled at
// the end of each cycle, like the chips do
always @(posedge clk) begin
    if( rst ) begin
        credit  <= 0;
        ev_pend <= 0;
        obj_hist<= 0;
    end else begin
        credit  <= credit + {8'd0,cen5} - {8'd0,cmt};
        if( cen5 ) obj_hist <= { obj_hist[62:0], cpu_acc };
        if( ev_pend && cmt ) ev_cnt <= ev_cnt - 9'd1;
        if( ev_now ) ev_pend <= 0;
        if( line_end ) begin
            // V changes and the line buffers swap at H=1C0
            ev_pend <= 1;
            ev_cnt  <= credit - {8'd0,cmt};
            ev_v    <= vdump==9'h103 ? 9'd0 : vdump+9'd1;
        end
        // a CPU access when the PAL checks DMAEND (end of H=1C1) cancels
        // the line pass
        if( cen5 && !hvis && hdump[8:1]==8'hc1 ) ev_cpu <= cpu_acc;
    end
end

// Engine
always @(posedge clk) begin
    if( rst ) begin
        st       <= IDLE;
        dma      <= 0;
        restart  <= 0;
        swap_n   <= 1;
        st_pend  <= 0;
        lost     <= 0;
        obj_done <= 0;
        ord_we   <= 0;
        cfl_go   <= 0;
        col_sum  <= 0;
        cnt_ok   <= 0;
        sub      <= 0;
        vc       <= 0;
    end else begin
        swap_n <= 1;
        ord_we <= 0;
        cfl_go <= 0;
        if( st_pend && cmt ) st_cnt <= st_cnt - 2'd1;
        if( cmt ) obj_done <= 0;
        if( col_sumclr ) col_sum <= 0;
        if( cfl_go && cfl_acc!=0 ) col_sum <= 1;
        if( ev_now ) begin
            // line start (H=1C0): V changes and the line buffers swap
            swap_n  <= 0;
            vc      <= flip ? 8'hde - ev_v[7:0] : ev_v[7:0];
            sub     <= 0; // a pending pixel is read again from the new buffer
            st_pend <= 1;
            st_cnt  <= 2;
        end else if( st_now ) begin
            // /DMA ON from the PAL at H=1C1, first sequencer cycle at 1C2
            st_pend <= 0;
            lost    <= 0;
            if( ev_v==9'h103 ) begin
                // /1LINE: frame pass
                st       <= ev_cpu ? IDLE : FRM;
                dma      <= ~ev_cpu;
                restart  <= 0;
                cnt_ok   <= 0;
                n        <= 0;
                hc       <= 0;
                rcnt     <= 0;
                ord_addr <= 0;
            end else if( !ev_v[8] && ev_v[7:0]<=8'hdf && !dma && !ev_cpu && !lost ) begin
                if( st==DRAW ) begin
                    restart <= 1; // sprite 31 still being drawn
                end else begin
                    st       <= CMP;
                    dma      <= 1;
                    n        <= 0;
                    rcnt     <= 0;
                    ord_addr <= 0;
                end
            end
        end else if( obj_now ) begin
            // /OBJ resets the sequencer and forces DMAEND: no more sprites
            // until the next line start. If it comes at the end of the third
            // or fourth cycle of a hit, the PTEND flip-flop (cleared by the
            // delayed fsm3 signal) still lets the sprite be drawn. At the end
            // of the third cycle, the pointer is not written back to word 5
            obj_done <= 1;
            dma      <= 0;
            restart  <= 0;
            if( st==HIT && hc==3 ) wb_skip <= 1;
            if( !(st==HIT && hc>=3) && !(st==DRAW && px0) ) begin
                if( st==DRAW && any_col ) begin
                    cfl_go  <= 1;
                    cfl_n   <= n;
                    cfl_acc <= colacc;
                end
                st     <= IDLE;
                cnt_ok <= 0;
            end
        end else case( st )
            IDLE: cnt_ok <= 0;
            CMP: begin
                // word 0. RAM data are valid two clocks after the address
                if( rcnt!=2 ) rcnt <= rcnt + 4'd1;
                if( rcnt==0 ) ord_addr[0] <= 1;
                if( rcnt==1 ) top <= ord_data;
                if( cmt ) begin
                    rcnt <= 0;
                    hc   <= 0;
                    if( objend && !end_ign ) begin
                        dma  <= 0;
                        lost <= end_late;
                        st   <= IDLE;
                    end else if( inzone && !objend ) begin
                        ord_addr <= { 2'd0, n, 4'h2 };
                        wb_skip  <= 0;
                        st       <= HIT;
                    end else begin
                        n        <= n + 5'd1;
                        ord_addr <= { 2'd0, n+5'd1, 4'd0 };
                        if( n==31 && !end_ign ) begin
                            dma  <= 0;
                            lost <= end_late;
                            st   <= IDLE;
                        end
                    end
                end
            end
            HIT: begin
                // reads words 1, 2 and 5, writes word 5 back
                if( cmt ) hc <= hc + 3'd1;
                // the write back is done in the fourth cycle
                if( rcnt!=4'd9 && !(rcnt==7 && !(hc==3 && cmt)) ) rcnt <= rcnt + 4'd1;
                case( rcnt )
                    0: ord_addr[3:0] <= 4'h3;
                    1: begin
                        ord_addr[3:0] <= 4'h4;
                        xpos <= { 1'b0, ord_data };
                    end
                    2: begin
                        ord_addr[3:0] <= 4'h5;
                        { xclip, xpos } <= { 1'b0, ord_data[0], xpos[7:0] } + { 1'b0, sys1 ? 9'd0 : XOFFSET };
                        bank <= { ord_data[5], ord_data[6], ord_data[7] };
                    end
                    3: begin ord_addr[3:0] <= 4'ha; b4 <= ord_data; end
                    4: begin ord_addr[3:0] <= 4'hb; b5 <= ord_data; end
                    5: b10 <= ord_data;
                    6: cnt <= { b5, b4 } + { ord_data, b10 };
                    7: begin
                        cnt_ok <= 1;
                        if( hc==3 && cmt ) begin
                            ord_addr[3:0] <= 4'ha;
                            ord_din  <= cnt[7:0];
                            ord_we   <= ~wb_skip;
                            if( n==31 && !end_ign ) begin
                                dma  <= 0; // DMAEND, the drawing goes on
                                lost <= end_late;
                            end
                        end
                    end
                    8: begin
                        ord_addr[3:0] <= 4'hb;
                        ord_din  <= cnt[15:8];
                        ord_we   <= ~wb_skip;
                    end
                    default:;
                endcase
                if( rcnt==9 && (hc==4 || (hc==3 && cmt)) ) begin
                    st      <= DRAW;
                    px0     <= 1;
                    sub     <= 0;
                    k       <= 0;
                    colacc  <= 0;
                    any_col <= 0;
                end
            end
            DRAW: begin
            if( cmt ) px0 <= 0;
            case( sub )
                0: if( dhit ) begin
                    col <= nib;
                    if( cmt ) begin
                        if( nib==4'hf ) begin
                            // PTEND
                            if( any_col ) begin
                                cfl_go  <= 1;
                                cfl_n   <= n;
                                cfl_acc <= colacc;
                            end
                            cnt_ok   <= 0;
                            n        <= n + 5'd1;
                            rcnt     <= 0;
                            ord_addr <= { 2'd0, n+5'd1, 4'd0 };
                            st       <= CMP;
                            if( !dma ) begin
                                restart <= 0;
                                dma     <= restart;
                                if( restart ) begin
                                    n        <= 0;
                                    ord_addr <= 0;
                                end else begin
                                    st <= IDLE;
                                end
                            end
                        end else begin
                            // transparent
                            xpos <= xpos + 9'd2;
                            if( xpos[8:1]==8'hff ) xclip <= 1;
                            k    <= ~k;
                            if( k ) cnt <= cnt[15] ? cnt-16'd1 : cnt+16'd1;
                        end
                    end else if( nib!=4'hf && nib!=0 ) begin
                        wa_e <= xpos[8:1] + { 7'd0, xpos[0] };
                        wa_o <= xpos[8:1];
                        sub  <= 1;
                    end
                end
                1: sub <= 2;
                2: if( cmt ) begin
                    // previous line buffer data are valid now
                    if( old_we[3:0]!=0 && !edge_dot && !xclip ) begin
                        colacc[ old_we[8:4] ] <= 1;
                        any_col <= 1;
                    end
                    if( old_wo[3:0]!=0 && !xclip ) begin
                        colacc[ old_wo[8:4] ] <= 1;
                        any_col <= 1;
                    end
                    xpos <= xpos + 9'd2;
                    if( xpos[8:1]==8'hff ) xclip <= 1;
                    k    <= ~k;
                    if( k ) cnt <= cnt[15] ? cnt-16'd1 : cnt+16'd1;
                    sub  <= 0;
                end
                default: sub <= 0;
            endcase
            end
            FRM: begin
                // word 0 (OBJEND check), then word 3 is copied to word 5
                if( cmt ) hc <= hc + 3'd1;
                // the write is done in the fifth cycle
                if( rcnt!=4'd5 && !(rcnt==3 && !(hc==4 && cmt)) ) rcnt <= rcnt + 4'd1;
                case( rcnt )
                    0: ord_addr[3:0] <= 4'h6;
                    1: begin ord_addr[3:0] <= 4'h7; top <= ord_data; end
                    2: b4 <= ord_data;
                    3: if( hc==4 && cmt ) begin
                        b5       <= ord_data;
                        ord_addr[3:0] <= 4'ha;
                        ord_din  <= b4;
                        ord_we   <= 1;
                    end
                    4: begin
                        ord_addr[3:0] <= 4'hb;
                        ord_din  <= b5;
                        ord_we   <= 1;
                    end
                    default:;
                endcase
                if( cmt && hc==0 && objend ) begin
                    dma <= 0;
                    st  <= IDLE;
                end else if( rcnt==5 && (hc==5 || (hc==4 && cmt)) ) begin
                    n        <= n + 5'd1;
                    hc       <= 0;
                    rcnt     <= 0;
                    ord_addr <= { 2'd0, n+5'd1, 4'd0 };
                    if( n==31 ) begin
                        dma <= 0;
                        st  <= IDLE;
                    end
                end
            end
            default: st <= IDLE;
        endcase
    end
end

// ROM cache: the word of the current pointer and the next one
always @(posedge clk) begin
    if( rst ) begin
        rom_cs <= 0;
        vld0   <= 0;
        vld1   <= 0;
        mru    <= 0;
    end else begin
        if( hit0 && cnt_ok ) mru <= 0;
        if( hit1 && cnt_ok ) mru <= 1;
        if( !rom_cs ) begin
            if( cnt_ok && !dhit ) begin
                rom_addr <= dtag;
                fslot    <= ~mru;
                rom_cs   <= 1;
                settle   <= 0;
            end else if( cnt_ok && st==DRAW && !phit ) begin
                rom_addr <= ptag;
                fslot    <= hit0;
                rom_cs   <= 1;
                settle   <= 0;
            end
        end else begin
            if( settle!=3 ) settle <= settle+2'd1;
            if( rom_ok && settle==3 ) begin
                if( fslot ) begin
                    dat1 <= rom_data;
                    tag1 <= rom_addr;
                    vld1 <= 1;
                end else begin
                    dat0 <= rom_data;
                    tag0 <= rom_addr;
                    vld0 <= 1;
                end
                rom_cs <= 0;
            end
        end
    end
end

// Display: each buffer is read and erased on its own dots
always @(posedge clk) begin
    pxl_cen_l <= pxl_cen;
    rd_dly    <= rd_dly<<1;
    if( pxl_cen_l ) begin
        rd_odd    <= hdump[0];
        rd_dly[0] <= hvis;
    end
    if( rd_dly[2] ) pxl <= rd_odd ? rd_o : rd_e;
end

// Collision RAM: row = sprite drawn, bit = sprite underneath
// The collisions of each sprite line are ORed into its row
always @(posedge clk) begin
    if( rst ) begin
        cfl_st <= 0;
    end else case( cfl_st )
        0: if( cfl_go ) cfl_st <= 1;
        1: cfl_st <= 2;
        default: cfl_st <= 0;
    endcase
end

always @(posedge clk) begin
    cpu_we <= 0;
    if( col_clr ) begin
        cpu_st <= 1;
    end else case( cpu_st )
        1: cpu_st <= 2;
        2: begin
            cpu_mask <= crow_cpu & ~(32'd1<<col_addr[4:0]);
            cpu_we   <= 1;
            cpu_st   <= 0;
        end
        default: cpu_st <= 0;
    endcase
end

jtframe_obj_buffer_rd #(.DW(9),.AW(8),.ALPHAW(4),.ALPHA(0)) u_even(
    .clk        ( clk           ),
    .LHBL       ( swap_n        ),
    .flip       ( flip          ),
    .wr_data    ( { n, col }    ),
    .wr_addr    ( ad_e          ),
    .we         ( we_e          ),
    .rd_addr    ( hdump[8:1]    ),
    .rd         ( pxl_cen_l & hvis & ~hdump[0] ),
    .rd_data    ( rd_e          ),
    .wr_old     ( old_e         )
);

jtframe_obj_buffer_rd #(.DW(9),.AW(8),.ALPHAW(4),.ALPHA(0)) u_odd(
    .clk        ( clk           ),
    .LHBL       ( swap_n        ),
    .flip       ( flip          ),
    .wr_data    ( { n, col }    ),
    .wr_addr    ( ad_o          ),
    .we         ( we_o          ),
    .rd_addr    ( hdump[8:1]    ),
    .rd         ( pxl_cen_l & hvis & hdump[0] ),
    .rd_data    ( rd_o          ),
    .wr_old     ( old_o         )
);

jtframe_dual_ram #(.DW(32),.AW(5)) u_colram(
    .clk0   ( clk       ),
    .data0  ( crow_new  ),
    .addr0  ( cfl_n     ),
    .we0    ( crow_we   ),
    .q0     ( crow_eng  ),
    .clk1   ( clk       ),
    .data1  ( cpu_mask  ),
    .addr1  ( col_addr[9:5] ),
    .we1    ( cpu_we    ),
    .q1     ( crow_cpu  )
);

`ifdef SIMULATION
// statistics: lines where the DMA overflows, CPU aborts and the largest lag
integer ovf_cnt=0, abort_cnt=0, lag_max=0, frm_cnt=0;
always @(posedge clk) begin
    if( {23'd0,credit} > lag_max ) lag_max <= {23'd0,credit};
    if( ev_now && dma && ev_v!=9'h103 ) ovf_cnt <= ovf_cnt + 1;
    if( obj_now ) abort_cnt <= abort_cnt + 1;
    if( ev_now && ev_v==9'h103 ) begin
        if( ovf_cnt!=0 || abort_cnt!=0 || lag_max>4 )
            $display("jtsys1_obj: frame %0d overflowing lines %0d, CPU aborts %0d (max lag %0d)",
                frm_cnt, ovf_cnt, abort_cnt, lag_max);
        frm_cnt   <= frm_cnt + 1;
        lag_max   <= 0;
        ovf_cnt   <= 0;
        abort_cnt <= 0;
    end
    if( hvis && hdump==0 && ev_pend && pxl_cen )
        $display("jtsys1_obj: line start applied too late (lag %0d)", credit);
end
`endif

endmodule
