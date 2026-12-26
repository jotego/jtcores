`timescale 1ns / 1ps

module test;

`include "test_tasks.vh"

localparam HTOTAL = 424;
localparam VTOTAL = 262;

reg         rst = 1'b1;
reg         clk = 1'b0;
reg         div = 1'b0;
wire        pxl_cen  = div;
wire        pxl2_cen = 1'b1;

wire        zero1   = 1'b0;
wire        one1    = 1'b1;
wire [ 1:0] dsn_idl = 2'b11;
wire [ 2:0] zero3   = 3'd0;
wire [ 3:0] gfx_all = 4'hf;
wire [ 4:0] zero5   = 5'd0;
wire [ 7:0] zero8   = 8'd0;
wire [15:0] zero16  = 16'd0;
wire [17:0] zero18  = 18'd0;
wire [31:0] zero32  = 32'd0;

wire        HS, VS, LHBL, LVBL, flip, sdakn, odakn;
wire        rom0_cs, rom1_cs, orom_cs;
wire [ 7:0] ioctl_din, debug_view;
wire [12:1] objram_addr;
wire [11:1] palram_addr;
wire [15:2] ram_addr;
wire [19:2] rom0_addr, rom1_addr, orom_addr;
wire [ 4:0] red, green, blue;

reg         hs_l = 1'b0, vs_l = 1'b0, lhbl_l = 1'b1;
reg  [ 3:0] pre_hs_sh = 4'd0;
integer     hcnt = 0, hvis = 0, hhs = 0, hfp = 0, hbp = 0;
integer     vcnt = 0, vvis = 0, vvs = 0, frames = 0;
reg         in_fp = 1'b0, in_bp = 1'b0;

always #5 clk = ~clk;

always @(posedge clk) begin
    div <= ~div;
end

jtrastan_video uut(
    .rst               ( rst         ),
    .clk               ( clk         ),
    .pxl_cen           ( pxl_cen     ),
    .pxl2_cen          ( pxl2_cen    ),
    .opwolf            ( zero1       ),
    .rbisland          ( zero1       ),
    .LVBL              ( LVBL        ),
    .LHBL              ( LHBL        ),
    .HS                ( HS          ),
    .VS                ( VS          ),
    .flip              ( flip        ),
    .main_addr         ( zero18      ),
    .main_dout         ( zero16      ),
    .main_dsn          ( dsn_idl     ),
    .main_rnw          ( one1        ),
    .scr_cs            ( zero1       ),
    .obj_cs            ( zero1       ),
    .obj_pal           ( zero3       ),
    .sdakn             ( sdakn       ),
    .odakn             ( odakn       ),
    .ioctl_addr        ( zero5       ),
    .ioctl_din         ( ioctl_din   ),
    .objram_addr       ( objram_addr ),
    .objram_dout       ( zero16      ),
    .palram_addr       ( palram_addr ),
    .palram_video_data ( zero16      ),
    .ram_addr          ( ram_addr    ),
    .ram_data          ( zero32      ),
    .rom0_addr         ( rom0_addr   ),
    .rom0_data         ( zero32      ),
    .rom0_cs           ( rom0_cs     ),
    .rom0_ok           ( one1        ),
    .rom1_addr         ( rom1_addr   ),
    .rom1_data         ( zero32      ),
    .rom1_cs           ( rom1_cs     ),
    .rom1_ok           ( one1        ),
    .orom_addr         ( orom_addr   ),
    .orom_data         ( zero32      ),
    .orom_ok           ( one1        ),
    .orom_cs           ( orom_cs     ),
    .red               ( red         ),
    .green             ( green       ),
    .blue              ( blue        ),
    .gfx_en            ( gfx_all     ),
    .debug_bus         ( zero8       ),
    .debug_view        ( debug_view  )
);

initial begin
    repeat(32) @(posedge clk);
    rst = 1'b0;
end

always @(posedge clk) if( !rst && pxl_cen ) begin
    hs_l      <= HS;
    vs_l      <= VS;
    lhbl_l    <= LHBL;
    pre_hs_sh <= { pre_hs_sh[2:0], uut.u_obj.HS };

    if( frames > 0 ) begin
        assert_msg( HS == pre_hs_sh[3], "HS must lag preHS by 4 pxl_cen cycles" );
    end

    if( !LHBL && lhbl_l ) begin
        if( frames > 1 ) begin
            assert_msg( hvis == 320, "Active horizontal width must be 320 px" );
        end
        hvis  <= 0;
        hfp   <= 1;
        in_fp <= 1'b1;
    end else if( LHBL && !lhbl_l ) begin
        if( frames > 1 ) begin
            assert_msg( hbp == 44, "Horizontal back porch must be 44 px" );
        end
        hbp   <= 0;
        in_bp <= 1'b0;
        hvis  <= 1;
    end else begin
        if( LHBL )  hvis <= hvis + 1;
        if( in_fp ) hfp  <= hfp + 1;
        if( in_bp ) hbp  <= hbp + 1;
    end

    if( HS && !hs_l ) begin
        if( frames > 1 ) begin
            assert_msg( hcnt == HTOTAL, "Total horizontal period must be 424 px" );
            assert_msg( hfp == 44,      "Horizontal front porch must be 44 px" );
        end
        hcnt  <= 1;
        hhs   <= 1;
        in_fp <= 1'b0;
        vcnt  <= vcnt + 1;
        if( LVBL ) vvis <= vvis + 1;
        if( VS || (VS && !vs_l) ) vvs <= vvs + 1;
    end else if( !HS && hs_l ) begin
        if( frames > 1 ) begin
            assert_msg( hhs == 16, "HSync pulse width must be 16 px" );
        end
        hcnt  <= hcnt + 1;
        hbp   <= 1;
        in_bp <= 1'b1;
    end else begin
        hcnt <= hcnt + 1;
        if( HS ) hhs <= hhs + 1;
    end

    if( VS && !vs_l ) begin
        assert_msg( HS && !hs_l, "VSync rising edge must align with HSync start" );
        if( frames > 1 ) begin
            assert_msg( vcnt == VTOTAL, "Total vertical period must be 262 lines" );
            assert_msg( vvis == 240,    "Active vertical height must be 240 lines" );
            assert_msg( vvs == 4,       "VSync pulse width must be 4 lines" );
        end
        vcnt   <= 1;
        vvis   <= 0;
        vvs    <= 1;
        frames <= frames + 1;
        if( frames == 4 ) pass();
    end else if( !VS && vs_l ) begin
        assert_msg( HS && !hs_l, "VSync falling edge must align with HSync start" );
    end
end

initial begin
    #(10 * 8 * HTOTAL * VTOTAL * 7);
    fail();
end

endmodule
