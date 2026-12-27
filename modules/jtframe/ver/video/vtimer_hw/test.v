`timescale 1ns / 1ps

module test;

`include "test_tasks.vh"

localparam HTOTAL=546, VTOTAL=264;

reg        clk=0, hs_l=1, vs_l=1, lhbl_l=1, lvbl_l=1;
wire [9:0] h;
wire [8:0] vdump;
wire       lhbl, lvbl, hs, vs;
integer    hcnt=0, vcnt=0, hvis=0, vvis=0, lines=0, frames=0;

always #5 clk=~clk;

jtframe_vtimer #(
    .HW         ( 10        ),
    .HCNT_END   ( 10'd545   ),
    .HB_END     ( 10'd64    ),
    .HB_START   ( 10'd448   ),
    .HS_START   ( 10'd499   ),
    .HS_END     ( 10'd539   ),
    .H_VB       ( 10'd498   ),
    .H_VSYNC    ( 10'd499   ),
    .VCNT_END   ( 9'd263    ),
    .VB_END     ( 9'd15     ),
    .VB_START   ( 9'd239    ),
    .VS_START   ( 9'd253    ),
    .VS_END     ( 9'd256    )
) uut(
    .clk        ( clk       ),
    .pxl_cen    ( 1'b1      ),
    .vdump      ( vdump     ),
    .vrender    (           ),
    .vrender1   (           ),
    .H          ( h         ),
    .Hinit      (           ),
    .Vinit      (           ),
    .LHBL       ( lhbl      ),
    .LVBL       ( lvbl      ),
    .HS         ( hs        ),
    .VS         ( vs        )
);

always @(posedge clk) begin
    hs_l   <= hs;
    vs_l   <= vs;
    lhbl_l <= lhbl;
    lvbl_l <= lvbl;
    hcnt   <= hcnt+1;
    if( lhbl ) hvis <= hvis+1;
    if( lhbl && !lhbl_l && frames>1 ) assert_msg( h==10'd65, "Wrong LHBL start" );
    if( hs && !hs_l ) begin
        if( frames>1 ) begin
            assert_msg( hcnt==HTOTAL, "Wrong line length" );
            assert_msg( hvis==384,    "Wrong visible width" );
        end
        hcnt <= 1;
        hvis <= 0;
        vcnt <= vcnt+1;
        if( lvbl ) vvis <= vvis+1;
    end
    if( lvbl && !lvbl_l && frames>1 ) assert_msg( vdump==9'd15 && h==10'd499, "Wrong LVBL start" );
    if( vs && !vs_l ) begin
        assert_msg( hs && !hs_l, "VS must start with HS" );
        assert_msg( vdump==9'd254, "Wrong VS line" );
        if( frames>1 ) begin
            assert_msg( vcnt==VTOTAL, "Wrong number of lines" );
            assert_msg( vvis==224,    "Wrong number of visible lines" );
        end
        vcnt   <= 1;
        vvis   <= 0;
        frames <= frames+1;
        if( frames==4 ) pass();
    end
end

initial begin
    #(10*HTOTAL*VTOTAL*8);
    assert_msg( 0, "VS missing" );
end

endmodule
