/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-4-2022 */

// Taito PC060HA master/slave 4-bit communication controller.
module jtrastan_pc060(
    input           rst,
    input           clk,
    input           main_cen,
    input           snd_cen,
    input     [3:0] main_dout,
    output    [3:0] main_din,
    input           main_addr,
    input           main_rnw,
    input           main_cs,

    input     [3:0] snd_dout,
    output    [3:0] snd_din,
    input           snd_addr,
    input           snd_rnw,
    input           snd_cs,
    output          snd_nmin,
    output          snd_rst
);

jtrastan_pc060_gp u_core(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .main_cen   ( main_cen  ),
    .snd_cen    ( snd_cen   ),
    .main_dout  ( main_dout ),
    .main_din   ( main_din  ),
    .main_addr  ( main_addr ),
    .main_rnw   ( main_rnw  ),
    .main_cs    ( main_cs   ),
    .snd_dout   ( snd_dout  ),
    .snd_din    ( snd_din   ),
    .snd_addr   ( snd_addr  ),
    .snd_rnw    ( snd_rnw   ),
    .snd_cs     ( snd_cs    ),
    .in_port    ( 2'b00     ),
    .snd_nmin   ( snd_nmin  ),
    .snd_rst    ( snd_rst   )
);

endmodule

module jtrastan_pc060_gp(
    input           rst,
    input           clk,
    input           main_cen,
    input           snd_cen,
    input     [3:0] main_dout,
    output    [3:0] main_din,
    input           main_addr,
    input           main_rnw,
    input           main_cs,

    input     [3:0] snd_dout,
    output    [3:0] snd_din,
    input           snd_addr,
    input           snd_rnw,
    input           snd_cs,
    input     [1:0] in_port,
    output          snd_nmin,
    output          snd_rst
);

reg [3:0] mts_ram [0:3];
reg [3:0] stm_ram [0:3];
reg [2:0] msa, ssa;
reg [1:0] main_full, snd_full;
reg       subrst, nmi_en, amp;

reg       main_wr_l, main_rd_l, ma_wr_l, ma_rd_l;
reg       snd_wr_l,  snd_rd_l,  sa_wr_l, sa_rd_l;
reg [3:0] md_latch,  sd_latch;

wire       main_wr = main_cs & ~main_rnw;
wire       main_rd = main_cs &  main_rnw;
wire       snd_wr  = snd_cs  & ~snd_rnw;
wire       snd_rd  = snd_cs  &  snd_rnw;
wire [3:0] status  = { main_full, snd_full };

assign snd_rst  = subrst;
assign snd_nmin = ~(nmi_en & (|snd_full));

assign main_din = !main_addr     ? 4'h0 :
                  !msa[2]        ? stm_ram[msa[1:0]] :
                  (msa == 3'd4)  ? status :
                                   4'h0;

assign snd_din  = !snd_addr      ? 4'h0 :
                  !ssa[2]        ? mts_ram[ssa[1:0]] :
                  (ssa == 3'd4)  ? status :
                  (ssa == 3'd5)  ? { 2'b00, in_port } :
                                   4'h0;

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        mts_ram[0] <= 4'h0; mts_ram[1] <= 4'h0;
        mts_ram[2] <= 4'h0; mts_ram[3] <= 4'h0;
        stm_ram[0] <= 4'h0; stm_ram[1] <= 4'h0;
        stm_ram[2] <= 4'h0; stm_ram[3] <= 4'h0;
        msa        <= 3'd0;
        ssa        <= 3'd0;
        main_full  <= 2'b00;
        snd_full   <= 2'b00;
        subrst     <= 1'b0;
        nmi_en     <= 1'b0;
        amp        <= 1'b0;
        main_wr_l  <= 1'b0;
        main_rd_l  <= 1'b0;
        ma_wr_l    <= 1'b0;
        ma_rd_l    <= 1'b0;
        md_latch   <= 4'h0;
        snd_wr_l   <= 1'b0;
        snd_rd_l   <= 1'b0;
        sa_wr_l    <= 1'b0;
        sa_rd_l    <= 1'b0;
        sd_latch   <= 4'h0;
    end else begin
        if( main_cen ) begin
            main_wr_l <= main_wr;
            main_rd_l <= main_rd;
            if( main_wr ) begin
                ma_wr_l  <= main_addr;
                md_latch <= main_dout;
            end
            if( main_rd ) begin
                ma_rd_l  <= main_addr;
            end
        end

        if( snd_cen ) begin
            snd_wr_l <= snd_wr;
            snd_rd_l <= snd_rd;
            if( snd_wr ) begin
                sa_wr_l  <= snd_addr;
                sd_latch <= snd_dout;
            end
            if( snd_rd ) begin
                sa_rd_l  <= snd_addr;
            end
        end

        // Read post-increment and flag clear on strobe falling edge
        if( main_cen && !main_rd && main_rd_l && ma_rd_l ) begin
            if( !msa[2] ) msa <= msa + 3'd1;
            if( msa == 3'd1 ) main_full[0] <= 1'b0;
            if( msa == 3'd3 ) main_full[1] <= 1'b0;
        end

        if( snd_cen && !subrst && !snd_rd && snd_rd_l && sa_rd_l ) begin
            if( !ssa[2] ) ssa <= ssa + 3'd1;
            if( ssa == 3'd1 ) snd_full[0] <= 1'b0;
            if( ssa == 3'd3 ) snd_full[1] <= 1'b0;
        end

        // Write commit and flag set on strobe falling edge
        if( main_cen && !main_wr && main_wr_l ) begin
            if( !ma_wr_l ) begin
                msa <= md_latch[2:0];
            end else if( !msa[2] ) begin
                mts_ram[msa[1:0]] <= md_latch;
                msa <= msa + 3'd1;
                if( msa == 3'd1 ) snd_full[0] <= 1'b1;
                if( msa == 3'd3 ) snd_full[1] <= 1'b1;
            end else if( msa == 3'd4 ) begin
                subrst <= md_latch[0];
            end
        end

        if( snd_cen && !subrst && snd_wr && snd_addr && ssa == 3'd5 ) begin
            nmi_en <= 1'b0;
        end

        if( snd_cen && !subrst && !snd_wr && snd_wr_l ) begin
            if( !sa_wr_l ) begin
                ssa <= sd_latch[2:0];
            end else if( !ssa[2] ) begin
                stm_ram[ssa[1:0]] <= sd_latch;
                ssa <= ssa + 3'd1;
                if( ssa == 3'd1 ) main_full[0] <= 1'b1;
                if( ssa == 3'd3 ) main_full[1] <= 1'b1;
            end else begin
                case( ssa )
                    3'd4: amp    <= sd_latch[0];
                    3'd5: nmi_en <= 1'b0;
                    3'd6: nmi_en <= 1'b1;
                    default:;
                endcase
            end
        end

        if( subrst ) begin
            ssa       <= 3'd0;
            nmi_en    <= 1'b0;
            amp       <= 1'b0;
            main_full <= 2'b00;
            snd_full  <= 2'b00;
            snd_wr_l  <= 1'b0;
            snd_rd_l  <= 1'b0;
            sa_wr_l   <= 1'b0;
            sa_rd_l   <= 1'b0;
            sd_latch  <= 4'h0;
        end
    end
end

endmodule
