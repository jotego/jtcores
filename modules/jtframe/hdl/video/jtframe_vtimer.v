/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-5-2020 */


// Generic video timing generator
// By default vertical blanking and sync toggle with horizontal blanking and sync
// but some games make these signals toggle in the middle of the vertical ones
// See Side Arms for an example

// By default, H/V counters end with the blanking signal, for some games it
// may be useful to define the end count differently
// Depending on how the graphic hardware is designed, H/V count start and end values
// can be important, as well as when signals toggle (like in a 8-multiple of H)
// but these limitations can be trade off for different ones if the design is changed

// A default VS pulse of three lines and HS pulse of 4.5us will fit the TV standard
// but some games use different values
// See the parameter definition below to alter the needed parameters when
// instantiating the module

`ifndef VERILATOR_KEEP_VTIMER
/* verilator tracing_off */
`endif

module jtframe_vtimer #(
// Default values suit Contra arcade
parameter       HW       = 9,
parameter [8:0] V_START  = 9'd0,
                VB_START = 9'd239,
                VB_END   = 9'd255,
                VS_START = 9'd244,
                VS_END   = (VS_START+9'd3),
                VCNT_END = VB_END > VS_END ? VB_END : VS_END,
parameter [HW-1:0]
                HB_END   = 395,
                HB_START = HB_END-116,
                HS_START = 330,
                HS_END   = HS_START+27, // Default 4.5us for a 6MHz clock
                H_VB     = HB_START,
                H_VS     = HS_START,
                H_VNEXT  = HS_START,
                H_VSYNC  = HS_END,
                HINIT    = H_VNEXT,
                HJUMP    = 0, // set to 1 so the HCNT goes from 0 to FF and then from 180 to 1FF.
                              // HCNT_START and HCNT_END are ignored if HJUMP is set
                HCNT_END = HB_END > HS_END ? HB_END : HS_END,
                HCNT_START=0
)(
    input               clk,
    input               pxl_cen,
    output  reg [8:0]   vdump,
    output  reg [8:0]   vrender,    // 1 line ahead of vdump
    output  reg [8:0]   vrender1,   // 2 lines ahead
    output  reg [HW-1:0] H,
    output  reg         Hinit,
    output  reg         Vinit,
    output  reg         LHBL,
    output  reg         LVBL,
    output  reg         HS,
    output  reg         VS
);

localparam [HW-1:0] JUMP0='hFF, JUMP1='h180;

reg LVBL2, LVBL1;

`ifdef SIMULATION
initial begin
    // starts off at the beginning of the vertical blanking
    // to match MAME timing
    Hinit    = 0;
    Vinit    = 0;
    LVBL     = 0;
    LVBL1    = LVBL;
    LVBL2    = LVBL;
    HS       = 0;
    VS       = 0;
    LHBL     = 1;
    H        = HB_START;
    vdump    = VB_START;
    vrender  = vdump+1'd1;
    vrender1 = vrender+1'd1;

    // VS should be at least 3 line long
    // In the case the count is expressed in a funny way
    // with VS_END < VS_START, the check is not performed
    /* verilator lint_off CMPCONST */
    if ( !(VS_END<VS_START || (VS_END-VS_START)>=3) ) begin
        $display("%m assert failed ");
    end

    // HS length check is not exact because the pixel clock
    // is not known to the module
    if ( !(HS_END<HS_START || (HS_END-HS_START)>=27) ) begin
        $display("%m assert failed ");
    end
    /* verilator lint_on CMPCONST */
end
`endif

// H counter
always @(posedge clk) if(pxl_cen) begin
    Hinit <= H == HINIT;
    if( HJUMP[0] )
        H <= H==JUMP0 ? JUMP1 : H+1'd1;
    else
        H <= H == HCNT_END ? HCNT_START : H+1'd1;
end

always @(posedge clk) if(pxl_cen) begin
    if( H == H_VNEXT ) begin
        Vinit    <= vdump==VB_END;
        vrender1 <= vrender1==VCNT_END ? V_START : vrender1 + 9'd1;
        vrender  <= vrender1;
        vdump    <= vrender;
    end

    if( H == HB_START ) begin
        LHBL <= 0;
    end else if( H == HB_END ) LHBL <= 1;
    if( H == H_VB ) begin
        { LVBL, LVBL1 } <= { LVBL1, LVBL2 };
        case( vrender1 )
            VB_START: LVBL2 <= 0;
            VB_END:   LVBL2 <= 1;
            default:;
        endcase // vdump
    end

    if (H==HS_START) begin
        HS <= 1;
    end

    if (H==HS_END) begin
        HS <= 0;
    end

    if (H==H_VSYNC) begin
        if (vdump==VS_START) VS <= 1;
        if (vdump==VS_END  ) VS <= 0;
    end
end

`ifdef SIMULATION_VTIMER
reg LVBL_Last, LHBL_last, VS_last, HS_last;

wire new_line  = LHBL_last && !LHBL;
wire new_frame = LVBL_Last && !LVBL;
wire new_HS = HS && !HS_last;
wire new_VS = VS && !VS_last;

integer vbcnt=0, vcnt=0, hcnt=0, hbcnt=0, vs0, vs1, hs0, hs1;
integer framecnt=0;

`ifdef SIMULATION_VTIMER_FCLK
real fclk = `SIMULATION_VTIMER_FCLK;
`else
real fclk = 6e6;
`endif

initial begin
    $display("Using %f clock for the results table",fclk);
end

always @(posedge clk) if(pxl_cen) begin
    LHBL_last <= LHBL;
    HS_last   <= HS;
    VS_last   <= VS;
    if( new_HS ) hs1 <= hbcnt;
    if( new_VS ) vs1 <= vbcnt;
    if( new_line ) begin
        LVBL_Last <= LVBL;
        if( new_frame ) begin
            if( framecnt>0 ) begin
                $display("VB count = %3d (sync at %2d)", vbcnt, vs1 );
                $display("vdump  total = %3d (%.2f Hz)", vcnt, fclk/(hcnt*vcnt) );
                $display("HB count = %3d (sync at %2d)", hbcnt, hs1 );
                $display("H  total = %3d (%.2f Hz)", hcnt, fclk/hcnt );
                $display("-------------" );
            end
            vbcnt <= 1;
            vcnt  <= 1;
            framecnt <= framecnt+1;
        end else begin
            vcnt <= vcnt+1;
            if( !LVBL ) vbcnt <= vbcnt+1;
        end
        hbcnt <= 1;
        hcnt  <= 1;
    end else begin
        hcnt <= hcnt+1;
        if( !LHBL ) hbcnt <= hbcnt+1;
    end
end
`endif

endmodule
