`timescale 1ns/1ps

module test;

`include "test_tasks.vh"

localparam MAXLOOPS=10;

reg  rst=1, clk=0, cpu_cen=0;
reg  [ 8:0] hdump=9'h20;
reg  [ 2:0] pxl_cnt=0;
reg  [ 3:0] cpu_cnt=0;
wire tim1, tim2, pxl_cen;

wire [15:0] m_dout, s_dout, v_din, ma_dout, mb_dout, mo_dout;
wire [13:1] m_addr, s_addr, osha_addr;
wire [12:1] vram_addr;
wire [ 1:0] va_we, vb_we, vam_we, vas_we, vbm_we, vbs_we, osha_we, om_we, os_we;
wire        m_fail, s_fail;
reg         dma_bsy=0;
integer     loops, m_cnt=0, s_cnt=0;

always #10.172 clk=~clk;

assign pxl_cen = &pxl_cnt;

always @(posedge clk) begin
    pxl_cnt <= pxl_cnt+1'd1;
    if( pxl_cen ) hdump <= hdump==9'h19f ? 9'h20 : hdump+1'd1;
    cpu_cen <= cpu_cnt+4'd3 < cpu_cnt;
    cpu_cnt <= cpu_cnt+4'd3;
end

always @(posedge clk) begin
    #1;
    assert_msg( !(tim1 && tim2), "only one CPU at a time");
    assert_msg( !(pxl_cnt==4 && tim1!=(hdump[2:0]==4 || hdump[2:0]==5)), "main CPU turn is in pixels 4 and 5");
    assert_msg( !(pxl_cnt==4 && tim2!=(hdump[2:0]==6 || hdump[2:0]==7)), "sub CPU turn is in pixels 6 and 7");
    assert_msg( !m_fail, "main CPU access");
    assert_msg( !s_fail, "sub CPU access");
end

always @(posedge u_mcheck.ASn) m_cnt = m_cnt+1;
always @(posedge u_scheck.ASn) s_cnt = s_cnt+1;

initial begin
    repeat(10) @(posedge clk);
    rst=0;
    for(loops=0;loops<MAXLOOPS;loops=loops+1) begin
        #2_000_000;
    end
    assert_msg( m_cnt>1000 && s_cnt>1000, "both CPUs must access the memory");
    pass();
end

jtframe_ram16 #(.AW(13-1)) u_bram_scra(
    .clk    ( clk       ),
    .data   ( v_din     ),
    .addr   ( vram_addr ),
    .we     ( va_we     ),
    .q      ( ma_dout   )
);

jtframe_ram16 #(.AW(13-1)) u_bram_scrb(
    .clk    ( clk       ),
    .data   ( v_din     ),
    .addr   ( vram_addr ),
    .we     ( vb_we     ),
    .q      ( mb_dout   )
);

jtframe_ram16 #(.AW(14-1)) u_oram(
    .clk    ( clk       ),
    .data   ( v_din     ),
    .addr   ( osha_addr ),
    .we     ( osha_we   ),
    .q      ( mo_dout   )
);

memcheck #(0) u_mcheck(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .cpu_cen( cpu_cen   ),
    .tim    ( tim1      ),
    .addr   ( m_addr    ),
    .va_we  ( vam_we    ),
    .vb_we  ( vbm_we    ),
    .osha_we( om_we     ),
    .ma_dout( ma_dout   ),
    .mb_dout( mb_dout   ),
    .mo_dout( mo_dout   ),
    .dout   ( m_dout    ),
    .fail   ( m_fail    )
);

memcheck #(1) u_scheck(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .cpu_cen( cpu_cen   ),
    .tim    ( tim2      ),
    .addr   ( s_addr    ),
    .va_we  ( vas_we    ),
    .vb_we  ( vbs_we    ),
    .osha_we( os_we     ),
    .ma_dout( ma_dout   ),
    .mb_dout( mb_dout   ),
    .mo_dout( mo_dout   ),
    .dout   ( s_dout    ),
    .fail   ( s_fail    )
);

jttwin16_share u_share(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .hdump      ( hdump[2:0]),
    .dma_bsy    ( dma_bsy   ),
    .tim1       ( tim1      ),
    .tim2       ( tim2      ),

    .m_dout     ( m_dout    ),
    .s_dout     ( s_dout    ),
    .v_din      ( v_din     ),
    .m_addr     ( m_addr    ),
    .s_addr     ( s_addr    ),
    // shared RAM
    .shm_we     ( 2'd0      ),
    .shs_we     ( 2'd0      ),
    .shm_dout   (           ),
    .shs_dout   (           ),
    // video RAM multiplexers
    .vram_addr  ( vram_addr ),
    .osha_addr  ( osha_addr ),

    .om_we      ( om_we     ),
    .os_we      ( os_we     ),
    .oram_we    ( osha_we   ),

    .vam_we     ( vam_we    ),
    .vas_we     ( vas_we    ),
    .va_we      ( va_we     ),

    .vbm_we     ( vbm_we    ),
    .vbs_we     ( vbs_we    ),
    .vb_we      ( vb_we     )
);

endmodule

module memcheck(
    input         rst, clk, cpu_cen, tim,
    output [ 1:0] va_we, vb_we, osha_we,
    input  [15:0] ma_dout, mb_dout, mo_dout,
    output reg [15:0] dout=0,
    output [13:1] addr,
    output        fail
);


parameter [0:0] ID=0;
localparam IDLE=0, WRITE=1, DELAY_DSN=2, WAIT_DTACK=3, DELAY_RD=4, CHECK=5;
localparam MSB=5, TIMEOUT=4;
localparam [1:0] VA=0,VB=1,OBJ=2;

wire [ 15:0] dmux;
reg  [MSB:0] idle='h3f;
reg  [ 13:1] test_addr=0;
wire         dtack_n, oram_cs, vram_cs;
reg          ASn=1, RnW=1, DSn=1, ASnl=1, bad_check=0, tim_l=0, dtackl=1, late=0;
reg  [  6:0] tcnt=0;
reg  [  1:0] dsel=0;
wire [  1:0] we;
integer      rnd, timeout=0, st=0;

assign addr    = dsel!=OBJ ? {1'b0,ID[0],test_addr[11:1]} : {ID[0],test_addr[12:1]};
assign fail    = (ASnl && !dtack_n) || bad_check || timeout==TIMEOUT || late;
assign we      = {2{!ASn && !RnW && !DSn}};
assign va_we   = dsel==VA  ? we : 2'b0;
assign vb_we   = dsel==VB  ? we : 2'b0;
assign osha_we = dsel==OBJ ? we : 2'b0;
assign oram_cs = dsel==OBJ && !ASn;
assign vram_cs = dsel!=OBJ && !ASn;

always @(posedge clk) begin
    tcnt   <= tim && !tim_l ? 7'd1 : tcnt+7'd1;
    dtackl <= dtack_n;
    late   <= !dtack_n && dtackl && tcnt>4;
    ASnl  <= ASn;
    tim_l <= tim;
    rnd  <= $random;
    if( !ASn && tim && !tim_l ) begin
        timeout <= timeout+1;
        if(timeout==(TIMEOUT-1)) $display("Timeout (%d)",ID);
    end
    if( !ASn && ASnl ) timeout <= 0;
end

always @(posedge clk) if(cpu_cen) begin
    idle <= idle-6'd1;
    case(st)
        IDLE: begin
            ASn  <= 1;
            RnW  <= 1;
            DSn  <= 1;
            dsel <= rnd[1:0]%3;
            if(idle==0) st <= WRITE;
        end
        WRITE: begin
            ASn  <= 1'b0;
            RnW  <= 1'b0;
            test_addr <= rnd[15-:11];
            dout <= rnd[31:16];
            st   <= DELAY_DSN;
        end
        DELAY_DSN: begin
            DSn <= 0;
            st  <= WAIT_DTACK;
        end
        WAIT_DTACK: if(!dtack_n) begin
            ASn  <= 1;
            RnW  <= 1;
            DSn  <= 1;
            idle <= {1'b1,rnd[MSB-1:0]};
            st   <= DELAY_RD;
        end
        DELAY_RD: if(idle==0) begin
            ASn <= 0;
            DSn <= 0;
            st  <= CHECK;
        end
        CHECK: if(!dtack_n) begin
            ASn  <= 1;
            DSn  <= 1;
            if(dmux!==dout) begin
                $display("%X!==%X (%d)",dmux,dout,ID);
                bad_check <= 1;
            end
            idle <= {1'b1, rnd[MSB-1:0]};
            st   <= IDLE;
        end
    endcase
end

jttwin16_dtack u_dtack(
    .clk        ( clk       ),
    .oram_cs    ( oram_cs   ),
    .vram_cs    ( vram_cs   ),
    .oeff_cs    (           ),
    .dma_bsy    ( 1'b0      ),
    .ASn        ( ASn       ),
    .tim        ( tim       ),
    .ab_sel     ( dsel==VA  ),
    .pre_dtackn ( 1'b1      ),
    .ma_dout    ( ma_dout   ),
    .mb_dout    ( mb_dout   ),
    .mo_dout    ( mo_dout   ),
    .vdout      ( dmux      ),
    .DTACKn     ( dtack_n   )
);

endmodule
