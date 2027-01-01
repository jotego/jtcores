module line_req(
    input         rst, clk, steady,
    output [ 7:0] burstcnt,
    output [28:0] addr,
    output        rd, we,
    output [ 7:0] be,
    output [63:0] din,
    input         busy,
    input  [63:0] dout,
    input         ready,
    output        fb_done, line, fb_clr,
    output reg [15:0] lines
);

reg [ 2:0] div;
reg [ 8:0] h;
reg        lhbl, cen, done;
reg [ 9:0] gap;
reg [ 7:0] ln_v;
wire [8:0] fb_addr;

always @(posedge clk) begin
    if( rst ) begin
        div<=0; h<=0; lhbl<=0; cen<=0; done<=0; gap<=30; ln_v<=0; lines<=0;
    end else begin
        div <= div+3'd1;
        cen <= &div;
        if( cen ) begin
            h    <= h==399 ? 9'd0 : h+9'd1;
            lhbl <= h>=80;
        end
        if( fb_done ) begin
            done  <= 0;
            ln_v  <= ln_v+8'd1;
            lines <= lines+16'd1;
            gap   <= { ln_v[2:0]*3'd3, 7'd9 };
        end else if( gap!=0 ) gap <= gap-10'd1;
        else done <= 1;
    end
end

jtframe_lfbuf_ddr_ctrl u_ctrl(
    .rst            ( rst       ),
    .clk            ( clk       ),
    .steady         ( steady ),
    .pxl_cen        ( cen       ),
    .lhbl           ( lhbl      ),
    .ln_done        ( done      ),
    .fb_keep        ( 1'b0      ),
    .vrender        ( ln_v      ),
    .ln_v           ( ln_v      ),
    .ln_last        ( 9'h1ff    ),
    .vs             ( 1'b0      ),
    .frame          ( 1'b0      ),
    .fb_blank       ( ln_v[5:3]==7 ),
    .fb_addr        ( fb_addr   ),
    .fb_din         ( {7'd0,fb_addr} ),
    .fb_clr         ( fb_clr    ),
    .fb_done        ( fb_done   ),
    .fb_dout        (           ),
    .rd_addr        (           ),
    .line           ( line      ),
    .scr_we         (           ),
    .ddram_clk      (           ),
    .ddram_busy     ( busy      ),
    .ddram_burstcnt ( burstcnt  ),
    .ddram_addr     ( addr      ),
    .ddram_dout     ( dout      ),
    .ddram_dout_ready( ready    ),
    .ddram_rd       ( rd        ),
    .ddram_din      ( din       ),
    .ddram_be       ( be        ),
    .ddram_we       ( we        ),
    .st_addr        ( 8'd0      ),
    .st_dout        (           )
);

endmodule
