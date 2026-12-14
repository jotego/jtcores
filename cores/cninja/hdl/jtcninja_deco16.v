/*  This file is part of JTCORES. GPLv3. See jtcninja_game.v header.
*/
module jtcninja_deco16 #(
    parameter BANKW = 1,
    parameter COLS  = 34,
    parameter HLAST = 375
)(
    input              rst,
    input              clk,
    input              pxl_cen,
    input       [ 8:0] hdump,
    input              line_start,
    input              reverse_x,
    input              en,
    input              render_en,
    input              pswap,
    input              tile16,

    input              slot,
    output             want_row,
    output             want_col,
    output reg  [ 9:0] src_x,
    input              row_ready,
    input       [ 9:0] row_x,
    input              tile_ready,
    input       [ 4:0] tile_attr,
    input [BANKW+18:2] tile_roma,

    output reg         rom_cs,
    output reg [BANKW+18:2] rom_addr,
    input       [31:0] rom_data,
    input              rom_ok,
    output      [ 7:0] pxl
);

localparam IDLE=0, ROW=1, ROW_WAIT=2, COLUMN=3, TILE_WAIT=4, GFXW=5, PUSH=6;
reg [ 2:0] st;
reg [ 2:0] xstart;
reg [ 5:0] colcnt;
reg [ 4:0] attr;
reg [31:0] gfx;
reg        fresh, rom_good;

assign want_row = render_en && st==ROW;
assign want_col = render_en && st==COLUMN && !rom_cs;

wire [6:0] next_col = src_x[9:3] + (reverse_x ? 7'd127 : 7'd1);

localparam FW = 2;
reg  [36:0] fifo[0:(1<<FW)-1];
reg  [FW:0] wptr, rptr;
wire        fifo_full  = wptr[FW-1:0]==rptr[FW-1:0] && wptr[FW]!=rptr[FW];
wire        fifo_empty = wptr==rptr;
wire [36:0] fifo_out   = fifo[rptr[FW-1:0]];
wire        rom_ready  = rom_cs && fresh && rom_good && rom_ok;
wire        empty_word = st==GFXW && rom_ready && rom_data==0;
wire        push_col   = render_en && !line_start && !fifo_full && (st==PUSH || empty_word);

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        st<=IDLE; colcnt<=0; src_x<=0; xstart<=0; attr<=0;
        rom_cs<=0; rom_addr<=0; fresh<=0; rom_good<=0; wptr<=0;
    end else begin
        rom_good <= rom_ok;
        if( rom_cs && !rom_ok ) fresh <= 1;
        if( rom_ready ) begin
            rom_cs <= 0;
            fresh  <= 0;
        end
        if( !render_en || line_start ) begin
            colcnt <= 0;
            wptr   <= 0;
            st     <= en && render_en ? ROW : IDLE;
        end else case( st )
        IDLE: ;
        ROW: if( slot ) st <= ROW_WAIT;
        ROW_WAIT: if( row_ready ) begin
            xstart <= row_x[2:0];
            src_x  <= {tile16 & row_x[9], row_x[8:3], 3'b0};
            st     <= COLUMN;
        end
        COLUMN: if( slot && want_col ) st <= TILE_WAIT;
        TILE_WAIT: if( tile_ready ) begin
            attr     <= tile_attr;
            rom_addr <= tile_roma;
            rom_cs   <= 1;
            fresh    <= 0;
            st       <= GFXW;
        end
        GFXW: if( rom_ready && !push_col ) begin
            gfx <= rom_data;
            st  <= PUSH;
        end
        PUSH: ;
        default: st <= IDLE;
        endcase
        if( push_col ) begin
            fifo[wptr[FW-1:0]] <= { empty_word ? 32'd0 : gfx, attr };
            wptr   <= wptr + 1'd1;
            colcnt <= colcnt + 6'd1;
            src_x  <= {tile16 & next_col[6], next_col[5:0], 3'b0};
            st     <= (colcnt>=COLS-6'd1) ? IDLE : COLUMN;
        end
    end
end

reg  [31:0] cgfx;
reg  [ 3:0] ccolour;
reg         ctfx, cur_vld, cactive;
reg  [ 2:0] pcnt;

wire        last_pixel = reverse_x ? pcnt==3'd0 : pcnt==3'd7;
wire        pop = !fifo_empty && (!cur_vld || (pxl_cen && cactive && last_pixel));
wire        line_top = pxl_cen & hdump==HLAST[8:0];

wire [2:0] bsel = ctfx ? pcnt : ~pcnt;
wire [7:0] plane0 = cgfx[ 7: 0];
wire [7:0] plane1 = cgfx[15: 8];
wire [7:0] plane2 = cgfx[23:16];
wire [7:0] plane3 = cgfx[31:24];
wire p0 = plane0[bsel];
wire p1 = plane1[bsel];
wire p2 = plane2[bsel];
wire p3 = plane3[bsel];
wire [3:0] draw_pxl = pswap ? { p1, p0, p3, p2 } : { p3, p2, p1, p0 };

assign pxl = (en & render_en & cur_vld) ? { ccolour, draw_pxl } : 8'd0;

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        rptr<=0; cur_vld<=0; cactive<=0; pcnt<=0; cgfx<=0; ccolour<=0; ctfx<=0;
    end else begin
        if( !render_en || line_start ) begin
            rptr <= 0; cur_vld <= 0; cactive <= 0;
        end else begin
            if( line_top ) begin
                pcnt    <= xstart;
                cactive <= 1;
            end else if( pxl_cen && cactive ) pcnt <= reverse_x ? pcnt-3'd1 : pcnt+3'd1;
            if( pop ) begin
                { cgfx, ccolour, ctfx } <= fifo_out;
                rptr    <= rptr + 1'd1;
                cur_vld <= 1;
            end
        end
    end
end

endmodule
