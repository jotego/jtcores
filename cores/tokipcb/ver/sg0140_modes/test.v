`timescale 1ns/1ps

module test;

localparam [9:0] AB_IDLE = {8'hff, 2'b00};
localparam [12:0] SORT_IDLE = 13'b0;
localparam [8:0] VC_IDLE = {4'h0, 5'b11111};
localparam [10:0] OH_IDLE = 11'b0;

wire clk, rst;
jtframe_test_clocks #(.TIMEOUT(20_000)) clocks(.clk(clk), .rst(rst));

reg cen = 1'b1, a_en = 1'b1, b_en = 1'b1, mask_a = 1'b0, mask_b = 1'b0;
reg [3:0] pic_a = 4'hf, pic_b = 4'hf, col_a = 4'h4, col_b = 4'h9;
reg rdclk = 1'b1, vfind = 1'b1, xsdts = 1'b1, ild2 = 1'b0, v1b = 1'b0, h2 = 1'b0;
reg [8:4] h = 5'd8;
reg [7:0] vpd = 8'd1;
reg odmarq = 1'b1, obusak = 1'b1, sdts = 1'b1, vorigin = 1'b0;
reg over256 = 1'b0, over48 = 1'b0, vrevd = 1'b0, objen = 1'b1;
reg vclk = 1'b0, vrev = 1'b0, nv256 = 1'b1;
reg noobj = 1'b1, hrev = 1'b0, ctlt1 = 1'b1, ctlt2 = 1'b1;
reg [8:4] ovd = 5'b0;

wire [9:0] ab_ref;
wire [12:0] sort_ref;
wire [8:0] vc_ref;
wire [10:0] oh_ref;

wire [9:0] ab_out [0:3];
wire [12:0] sort_out [0:3];
wire [8:0] vc_out [0:3];
wire [10:0] oh_out [0:3];

sg0140_absel absel (
    .clk(clk), .cen(cen), .MODE(2'b00),
    .PIC_A(pic_a), .COL_A(col_a), .COL_A_EN(a_en), .MASK_A(mask_a),
    .PIC_B(pic_b), .COL_B(col_b), .COL_B_EN(b_en), .MASK_B(mask_b),
    .Q(ab_ref[9:2]), .ON_A(ab_ref[1]), .ON_B(ab_ref[0])
);

sg0140_sort48 sort48 (
    .clk(clk), .rst(rst), .RDCLK(rdclk), .VFIND(vfind), .XSDTS(xsdts),
    .ILD2(ild2), .V1B(v1b), .NH2(~h2), .H2(h2), .H2_2(h2), .H(h),
    .OVER48(sort_ref[12]), .DMA2_EA(sort_ref[11:6]), .DMA2_OA(sort_ref[5:0])
);

sg0140_vcheck vcheck (
    .clk(clk), .rst(rst), .VPD(vpd), .ODMARQ(odmarq), .OBUSAK(obusak),
    .SDTS(sdts), .VORIGIN(vorigin), .OVER256(over256), .OVER48(over48),
    .VREVD_2(vrevd), .OBJEN_3(objen), .H2(h2), .RDCLK(rdclk), .VCLK(vclk),
    .VREV(vrev), .NV256(nv256), .VMT(vc_ref[8:5]), .EVNWR2(vc_ref[4]),
    .ODDWR2(vc_ref[3]), .OIBDIR(vc_ref[2]), .OBUSRQ(vc_ref[1]), .VFIND(vc_ref[0])
);

sg0140_ohmax ohmax (
    .clk(clk), .rst(rst), .NOOBJ(noobj), .OVD(ovd), .HREV(hrev),
    .CTLT1(ctlt1), .CTLT2(ctlt2), .OH(oh_ref[10:6]), .ADDR(oh_ref[5:1]),
    .NOOBJ_CT2(oh_ref[0])
);

genvar g;
generate
    for (g = 0; g < 4; g = g + 1) begin : modes
        localparam [1:0] STRAPS = g;
        sg0140 #(.MODE(STRAPS)) dut (
            .clk(clk), .rst(rst), .RDCLK(rdclk), .H2(h2),
            .cen(cen), .PIC_A(pic_a), .COL_A(col_a), .COL_A_EN(a_en), .MASK_A(mask_a),
            .PIC_B(pic_b), .COL_B(col_b), .COL_B_EN(b_en), .MASK_B(mask_b),
            .Q(ab_out[g][9:2]), .ON_A(ab_out[g][1]), .ON_B(ab_out[g][0]),
            .VFIND_IN(vfind), .XSDTS(xsdts), .ILD2(ild2), .V1B(v1b),
            .NH2(~h2), .H2_2(h2), .H(h), .OVER48_OUT(sort_out[g][12]),
            .DMA2_EA(sort_out[g][11:6]), .DMA2_OA(sort_out[g][5:0]),
            .VPD(vpd), .ODMARQ(odmarq), .OBUSAK(obusak), .SDTS(sdts),
            .VORIGIN(vorigin), .OVER256(over256), .OVER48_IN(over48),
            .VREVD_2(vrevd), .OBJEN_3(objen), .VCLK(vclk), .VREV(vrev), .NV256(nv256),
            .VMT(vc_out[g][8:5]), .EVNWR2(vc_out[g][4]), .ODDWR2(vc_out[g][3]),
            .OIBDIR(vc_out[g][2]), .OBUSRQ(vc_out[g][1]), .VFIND_OUT(vc_out[g][0]),
            .NOOBJ(noobj), .OVD(ovd), .HREV(hrev), .CTLT1(ctlt1), .CTLT2(ctlt2),
            .OH(oh_out[g][10:6]), .ADDR(oh_out[g][5:1]), .NOOBJ_CT2(oh_out[g][0])
        );
    end
endgenerate

integer ticks = 0;
task check_outputs;
    integer m;
    begin
        for (m = 0; m < 4; m = m + 1) begin
            if (ab_out[m] !== (m == 0 ? ab_ref : AB_IDLE))
                $fatal(1, "FAIL: ABSEL outputs at mode %02b tick %0d", m[1:0], ticks);
            if (sort_out[m] !== (m == 1 ? sort_ref : SORT_IDLE))
                $fatal(1, "FAIL: SORT48 outputs at mode %02b tick %0d", m[1:0], ticks);
            if (vc_out[m] !== (m == 2 ? vc_ref : VC_IDLE))
                $fatal(1, "FAIL: VCHECK outputs at mode %02b tick %0d", m[1:0], ticks);
            if (oh_out[m] !== (m == 3 ? oh_ref : OH_IDLE))
                $fatal(1, "FAIL: OHMAX outputs at mode %02b tick %0d", m[1:0], ticks);
        end
    end
endtask

task tick;
    begin
        // Check the combinational SORT48 pins before a sampling edge as well.
        #1;
        check_outputs();
        @(posedge clk);
        #1;
        ticks = ticks + 1;
        check_outputs();
        @(negedge clk);
    end
endtask

integer bank, entry;
initial begin
    // Let reset and the ABSEL palette preload settle before checking.
    @(negedge rst);
    @(negedge clk);
    tick();

    // A uses the old color on a capture pixel, while B bypasses its latch.
    pic_a = 4'h3; col_a = 4'h6;
    b_en = 1'b0;
    ctlt1 = 1'b0; ovd = 5'h15;
    odmarq = 1'b0;
    tick();
    if (ab_ref !== {8'h43, 2'b10} || oh_ref !== {5'h00, 5'h15, 1'b0} ||
        vc_ref !== {4'h0, 5'b11101})
        $fatal(1, "FAIL: A color prefetch, CHAR latch, or DMA request not exercised");

    // Simultaneous opaque inputs: B wins, and captures the new code live.
    pic_b = 4'h5; col_b = 4'hb; b_en = 1'b1; a_en = 1'b0;
    ctlt1 = 1'b1; ctlt2 = 1'b0; ovd = 5'h0f; hrev = 1'b1; noobj = 1'b0;
    odmarq = 1'b1; obusak = 1'b0; over256 = 1'b1; sdts = 1'b0;
    tick();
    if (ab_ref !== {8'hb5, 2'b11} || oh_ref !== {5'h10, 5'h15, 1'b1} ||
        vc_ref !== {4'h0, 5'b11001})
        $fatal(1, "FAIL: B color bypass, reversed HPOS, or DMA grant not exercised");

    rdclk = 1'b0;
    mask_b = 1'b1; b_en = 1'b0;
    ctlt2 = 1'b1;
    tick();
    if (ab_ref !== {8'h63, 2'b10} || vc_ref !== {4'h1, 5'b01000})
        $fatal(1, "FAIL: masked B or even-bank write not exercised");

    rdclk = 1'b1; vclk = 1'b1; vrev = 1'b1; vpd = 8'd238;
    cen = 1'b0; mask_a = 1'b1; col_b = 4'h2;
    tick();
    if (ab_ref !== {8'h63, 2'b10})
        $fatal(1, "FAIL: ABSEL clock gating not exercised");

    rdclk = 1'b0;
    cen = 1'b1; ctlt2 = 1'b0; noobj = 1'b1; hrev = 1'b0; ovd = 5'h07;
    tick();
    if (ab_ref !== AB_IDLE || oh_ref !== {5'h07, 5'h15, 1'b0} ||
        vc_ref !== {4'he, 5'b10000})
        $fatal(1, "FAIL: both masks, normal HPOS, or odd reversed write not exercised");

    // A second reverse cancels VREV. OBJEN and SDTS suppress candidate writes.
    rdclk = 1'b1; vrevd = 1'b1;
    mask_b = 1'b0; ctlt2 = 1'b1;
    tick();
    if (ab_ref !== {8'hb5, 2'b01})
        $fatal(1, "FAIL: B saved color not exercised");
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h1, 5'b10000})
        $fatal(1, "FAIL: per-descriptor reverse not exercised");
    rdclk = 1'b1; objen = 1'b0;
    tick();
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h0, 5'b11001})
        $fatal(1, "FAIL: OBJEN candidate suppression not exercised");
    rdclk = 1'b1; objen = 1'b1; sdts = 1'b1;
    tick();
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h0, 5'b11001})
        $fatal(1, "FAIL: SDTS candidate suppression not exercised");

    rdclk = 1'b1; sdts = 1'b0; over256 = 1'b0;
    tick();
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h0, 5'b10110})
        $fatal(1, "FAIL: padding and DMA release not exercised");

    over48 = 1'b1; pic_b = 4'hf;
    tick();
    if (ab_ref !== AB_IDLE || vc_ref !== {4'h0, 5'b11110})
        $fatal(1, "FAIL: transparent B or end-of-padding write suppression not exercised");

    // Both vertical reference levels update the next-line row and WR2 bank.
    rdclk = 1'b1; over48 = 1'b0; over256 = 1'b1;
    vorigin = 1'b1; vclk = 1'b0; vrev = 1'b0; vrevd = 1'b0; vpd = 8'd1;
    tick();
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h1, 5'b01110})
        $fatal(1, "FAIL: VORIGIN row restart not exercised");

    rdclk = 1'b1; vorigin = 1'b0; nv256 = 1'b0;
    tick();
    rdclk = 1'b0;
    tick();
    if (vc_ref !== {4'h2, 5'b10110})
        $fatal(1, "FAIL: NV256 row resynchronization not exercised");

    // Fill each SORT48 bank through the 48th transfer. The independent
    // VCHECK inputs above must not be coupled to these SORT48 signals.
    for (bank = 0; bank < 2; bank = bank + 1) begin
        v1b = bank[0]; ild2 = 1'b0; vfind = 1'b1;
        tick();
        ild2 = 1'b1;
        tick();
        rdclk = 1'b0; xsdts = 1'b0; vfind = 1'b0;
        tick();
        rdclk = 1'b1;
        tick();
        if ((v1b ? sort_ref[5:0] : sort_ref[11:6]) !== 6'd16)
            $fatal(1, "FAIL: XSDTS transfer suppression not exercised");
        xsdts = 1'b1;
        for (entry = 0; entry < 49; entry = entry + 1) begin
            rdclk = 1'b0;
            h2 = entry[0]; h = 5'd8 + entry[4:0] % 5'd24;
            tick();
            rdclk = 1'b1;
            tick();
        end
        if (sort_ref[12] !== 1'b1 || (v1b ? sort_ref[5:0] : sort_ref[11:6]) !== 6'd0)
            $fatal(1, "FAIL: SORT48 bank %0d did not reach its transfer limit", bank);
    end

    $display("PASS: all four SG0140 mode routes and inactive outputs (%0d clocks)", ticks);
    $finish;
end

endmodule
