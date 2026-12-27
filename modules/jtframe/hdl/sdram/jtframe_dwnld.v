/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 02-5-2020 */

// Produces the right signals for jtframe_sdram to get the ROM data
// A prom_we signal is used for the second half of the ROM byte stream

/* verilator lint_off WIDTH */
module jtframe_dwnld #(
    parameter        SDRAMW    = 23, // bank size, default = 8MB for 32MB SDRAM
    parameter        SIMFILE   = "rom.bin",
    parameter [26:0] PROM_START= `ifdef JTFRAME_PROM_START `JTFRAME_PROM_START `else ~27'd0 `endif,
    parameter [26:0] BA1_START = ~27'd0,
    parameter [26:0] BA2_START = ~27'd0,
    parameter [26:0] BA3_START = ~27'd0,
    parameter [26:0] HEADER    = `ifdef JTFRAME_HEADER `JTFRAME_HEADER `else 0 `endif,
    parameter [25:0] SWAB      = 0, // swap every pair of input bytes (SDRAM only)
    parameter        GFX8B0    = 0, // bit 0 for HHVVV  sequence
    parameter        GFX16B0   = 0, // bit 0 for HHVVVV sequence
    parameter        BALUT     = 0, // 1 to use the header as the start for banks and PROM sections
                                    // header format: two bytes for the offset of each bank and PROM
    parameter        BALUT_LEN = 5,
    parameter        BALUT_REVERSE = 1, // header offset bytes are low/high when set
    parameter        LUTSH     = 0, // bit shift to apply to ioctl_addr for BALUT comparisons
    parameter        XL        = 0,
    // Per-entry destination tables, active with BALUT!=0 and BALUT_MAP=1 (at most 8 entries).
    // Entry k is the k-th start in the header table (entry 0 is the first one). Defaults keep today's behaviour.
    // A byte at file offset A (without header) belongs to the last entry k with A >= start[k]. All BALUT_LEN
    // entries are used: an absent region gets the start of the next one, so that the later entry wins.
    // Its bank is BALUT_BA[k] and its in-bank byte address A-start[k]+BALUT_OFS[k]. With BALUT_ILV[k]=b!=0,
    // bit b of that address is added to the bank and removed from the address: {addr[26:b+1],addr[b-1:0]}.
    // PROM entries use the file offset as prog_addr, like the legacy path.
    // Requirements: BALUT_LEN<=8 and XL=0. The first data byte must come at least two clock cycles after
    // the last header-table byte (the table goes through two register stages), which only matters when
    // HEADER equals the table size (2*BALUT_LEN).
    parameter        BALUT_MAP = 0,   // 1: tables and entry-0 threshold active (bytes before entry 0 go to bank 0, offset 0)
    parameter [8*3-1:0]  BALUT_BA  = { 3'd7,3'd6,3'd5,3'd4,3'd3,3'd2,3'd1,3'd0 }, // 3 bits per entry, bank of entry k at [3*k+:3]
    parameter [8*27-1:0] BALUT_OFS = 0, // 27 bits per entry, byte offset in the bank of entry k at [27*k+:27]
    parameter [7:0]      BALUT_PROM= XL ? 8'h00 : 8'hf0, // bit k set: entry k goes to prom_we (default: entries >=4, >=8 with XL)
    parameter [8*5-1:0]  BALUT_ILV = 0  // 5 bits per entry at [5*k+:5]: address bit that selects the bank, 0 = no interleave
)(
    input                clk,
    input                ioctl_rom,
    input      [26:0]    ioctl_addr, // max 128 MB
    input      [ 7:0]    ioctl_dout,
    input                ioctl_wr,
    output reg [SDRAMW-1:1] prog_addr,
    output     [15:0]    prog_data,
    output reg [ 1:0]    prog_mask, // active low
    output reg           prog_we,
    output               prog_rd,
    output reg [ 1:0]    prog_ba,

    input                gfx4_en,   //  HVVV  -> VVVH
    input                gfx8_en,   // HHVVV  -> VVVHH
    input                gfx16_en,  // HHVVVV -> VVVVHH
    input                gfx16b_en, // VHHVVV -> VVVVHH
    input                gfx16c_en, //  HVVVV -> VVVVH

    output reg           prom_we,
    output reg           header,
    input                sdram_ack
);

`ifdef SIMULATION
initial begin
    if( BALUT>3 ) begin
        $display("BALUT must be 0-3");
        $finish;
    end
    if( BALUT_MAP!=0 && (XL!=0 || BALUT_LEN>8) ) begin
        $display("ERROR: %m BALUT_MAP needs XL=0 and BALUT_LEN<=8 (got XL=%0d BALUT_LEN=%0d)", XL, BALUT_LEN);
        $finish;
    end
end
`endif

localparam BA_EN   = BA1_START!=~27'd0 || BA2_START!=~27'd0 || BA3_START!=~27'd0 || BALUT!=0,
           PROM_EN = PROM_START!=~27'd0,
           MAP_EN  = BALUT_MAP!=0 && BALUT!=0 && BA_EN;
/* verilator lint_on  WIDTH */
reg  [ 7:0] data_out;
wire        is_prom;
reg  [26:0] part_addr, nohdr_addr;

assign prog_data = {2{data_out}};
assign prog_rd   = 0;

function [15:0] header_word;
    input [15:0] raw;
    begin
        header_word = BALUT_REVERSE ? raw : { raw[7:0], raw[15:8] };
    end
endfunction

function [26:0] header_offset;
    input [15:0] raw;
    reg   [15:0] word;
    begin
        word = header_word(raw);
        header_offset = {11'd0, word} << LUTSH;
    end
endfunction

always @(*) begin
    header    = HEADER!=0 && ioctl_addr < HEADER && ioctl_rom;
    nohdr_addr = ioctl_addr-HEADER;
    part_addr  = nohdr_addr;
    if( gfx4_en   ) part_addr[GFX8B0 +:4] = { nohdr_addr[GFX8B0 +:3], nohdr_addr[GFX8B0+3 +:1] }; // HVVV   -> VVVH
    if( gfx8_en   ) part_addr[GFX8B0 +:5] = { nohdr_addr[GFX8B0 +:3], nohdr_addr[GFX8B0+3 +:2] }; // HHVVV  -> VVVHH
    if( gfx16_en  ) part_addr[GFX16B0+:6] = { nohdr_addr[GFX16B0+:4], nohdr_addr[GFX16B0+4+:2] }; // HHVVVV -> VVVVHH
    if( gfx16b_en ) part_addr[GFX16B0+:6] = { nohdr_addr[GFX16B0+5], nohdr_addr[GFX16B0+:3],nohdr_addr[GFX16B0+3+:2] }; // VHHVVV -> VVVVHH
    if( gfx16c_en ) part_addr[GFX16B0+:5] = { nohdr_addr[GFX16B0+:4], nohdr_addr[GFX16B0+4+:1] }; //  HVVVV -> VVVVH
end

/////////////////////////////////////////////////
// Normal operation
reg  [ 2:0] bank;
reg  [26:0] eff_addr;
reg [2*9*8-1:0] ba_start=0; // 16 bits per offset
reg [SDRAMW-1:1] pend_addr;
reg [ 7:0] pend_data;
reg [ 1:0] pend_mask, pend_ba;
reg        pend_we;
reg        ioctl_wr1=0, ioctl_rom1=0, header1=0;
reg [ 7:0] ioctl_dout1=0;
reg [26:0] part_addr1=0;
wire       use_ioctl_wr, use_ioctl_rom, use_header;
wire [7:0] use_ioctl_dout;
wire [26:0] use_part_addr;
wire [ 7:0] balut_bit_addr = { ioctl_addr[4:0], 3'b000 };
wire [SDRAMW-1:1] nx_prog_addr = XL ? { bank[2], eff_addr[SDRAMW-2:1] } : eff_addr[SDRAMW-1:1];
wire [ 1:0] nx_prog_mask = (eff_addr[0]^SWAB[0]) ? 2'b10 : 2'b01;
wire [ 1:0] nx_prog_ba   = bank[1:0];
wire        sdram_pending = prog_we && !sdram_ack;

initial begin
    prog_addr = 0;
    prog_ba   = 0;
    prog_mask = 2'b11;
    prog_we   = 0;
    prom_we   = 0;
    bank      = 0;
    eff_addr  = 0;
    pend_we   = 0;
    pend_addr = 0;
    pend_data = 0;
    pend_mask = 2'b11;
    pend_ba   = 0;
    data_out  = 0;
end

assign use_ioctl_wr   = ioctl_wr1;
assign use_ioctl_rom  = ioctl_rom1;
assign use_ioctl_dout = ioctl_dout1;
assign use_header     = header1;
assign use_part_addr  = part_addr1;

always @(posedge clk) begin
    ioctl_wr1   <= ioctl_wr;
    ioctl_rom1  <= ioctl_rom;
    ioctl_dout1 <= ioctl_dout;
    header1     <= header;
    part_addr1  <= part_addr;
end

generate
    if( !MAP_EN ) begin : legacy
        reg [26:0] offset;

        always @(*) begin
            case( bank )
                3'd0: offset = 0;
                3'd1: offset = BALUT==0 ? BA1_START : header_offset(ba_start[16+:16]);
                3'd2: offset = BALUT==0 ? BA2_START : header_offset(ba_start[32+:16]);
                3'd3: offset = BALUT==0 ? BA3_START : header_offset(ba_start[48+:16]);
                3'd4: offset = XL && BALUT!=0 ? header_offset(ba_start[64+:16]) : 27'd0;
                3'd5: offset = XL && BALUT!=0 ? header_offset(ba_start[80+:16]) : 27'd0;
                3'd6: offset = XL && BALUT!=0 ? header_offset(ba_start[96+:16]) : 27'd0;
                3'd7: offset = XL && BALUT!=0 ? header_offset(ba_start[112+:16]) : 27'd0;
                default: offset = 0;
            endcase // bank
            eff_addr = use_part_addr-offset;
        end

        if( BALUT==0 || !BA_EN ) begin
            always @(use_part_addr) begin
                bank = !BA_EN ? 3'd0 : ( /* verilator lint_off UNSIGNED */
                        use_part_addr >= BA3_START ? 3'd3 : (
                        use_part_addr >= BA2_START ? 3'd2 : (
                        use_part_addr >= BA1_START ? 3'd1 : 3'd0 ))); /* verilator lint_on UNSIGNED */
            end
            assign is_prom = PROM_EN && use_part_addr>=PROM_START;
        end else begin
            // header table containing each bank start offset shifted by LUTSH bits
            always @(posedge clk) begin
                if ( ioctl_wr && ioctl_rom && header && ioctl_addr[6:0]<(BALUT_LEN<<1) ) begin
                    ba_start[balut_bit_addr+:8] <= ioctl_dout;
                end
            end
            /* verilator lint_off WIDTHEXPAND */
            always @* begin
                bank = 0;
                if( use_part_addr >= header_offset(ba_start[16+:16]) ) bank = 1;
                if( use_part_addr >= header_offset(ba_start[32+:16]) ) bank = 2;
                if( use_part_addr >= header_offset(ba_start[48+:16]) ) bank = 3;
                if( XL && BALUT_LEN>4 && use_part_addr >= header_offset(ba_start[64+:16]) ) bank = 4;
                if( XL && BALUT_LEN>5 && use_part_addr >= header_offset(ba_start[80+:16]) ) bank = 5;
                if( XL && BALUT_LEN>6 && use_part_addr >= header_offset(ba_start[96+:16]) ) bank = 6;
                if( XL && BALUT_LEN>7 && use_part_addr >= header_offset(ba_start[112+:16]) ) bank = 7;
            end
            assign is_prom = (!XL && BALUT_LEN>4 && use_part_addr >= header_offset(ba_start[64+:16])) ||
                             ( XL && BALUT_LEN>8 && use_part_addr >= header_offset(ba_start[128+:16]));
            /* verilator lint_on WIDTHEXPAND */
        end
    end else begin : regmap
        // Per-entry destination tables (BALUT_MAP=1)
        // Stage 1, in parallel with part_addr1: compare ioctl_addr with the
        // registered entry thresholds and register the selected entry's
        // delta, bank, PROM flag and interleave masks.
        // Stage 2: one subtraction, the interleave bit removal and the usual
        // prog_* registers.
        localparam integer TBL_BYTES = BALUT_LEN<<1;

        reg  [8*28-1:0] thr;        // entry start + HEADER, all ones for k>=BALUT_LEN
        reg  [8*27-1:0] delta;      // entry start - BALUT_OFS
        reg  [ 7:0] ge;
        reg  [26:0] sel_delta, sel_keep, sel_ilv, rel_addr;
        reg  [ 2:0] sel_ba;
        reg         sel_prom, tbl_wr;
        wire [27:0] ioctl_addr_x = { 1'b0, ioctl_addr };
        integer     k;

        assign is_prom = sel_prom;

        // header table, as in the legacy BALUT path
        always @(posedge clk) begin
            tbl_wr <= 0;
            if ( ioctl_wr && ioctl_rom && header && ioctl_addr[6:0]<TBL_BYTES[6:0] ) begin
                ba_start[balut_bit_addr+:8] <= ioctl_dout;
                tbl_wr <= 1;
            end
        end

        always @(posedge clk) begin
            for( k=0; k<8; k=k+1 ) begin
                thr[28*k+:28] <= k>=BALUT_LEN ? ~28'd0 :
                                 { 1'b0, header_offset(ba_start[16*k+:16]) } + { 1'b0, HEADER };
                delta[27*k+:27] <= header_offset(ba_start[16*k+:16]) - BALUT_OFS[27*k+:27];
            end
        end

        always @* begin
            for( k=0; k<8; k=k+1 ) ge[k] = ioctl_addr_x >= thr[28*k+:28];
        end

        // the last entry whose start has been reached wins
        // bytes before entry 0 go to bank 0, offset 0
        always @(posedge clk) begin
            sel_delta <= 0;
            sel_ba    <= 0;
            sel_prom  <= 0;
            sel_keep  <= ~27'd0;
            sel_ilv   <= 0;
            for( k=0; k<8; k=k+1 ) begin
                if( ge[k] ) begin
                    sel_delta <= delta[27*k+:27];
                    sel_ba    <= BALUT_BA[3*k+:3];
                    sel_prom  <= BALUT_PROM[k];
                    // address bits below the interleave bit stay in place
                    sel_keep  <= BALUT_ILV[5*k+:5]==0 ? ~27'd0 : ~(~27'd0 << BALUT_ILV[5*k+:5]);
                    sel_ilv   <= BALUT_ILV[5*k+:5]==0 ?   27'd0 :   27'd1 << BALUT_ILV[5*k+:5];
                end
            end
        end

        // interleave: bit ILV of the in-bank address selects the bank
        // (bank = BALUT_BA + bit) and is removed from the address
        always @* begin
            rel_addr = use_part_addr - sel_delta;
            eff_addr = (rel_addr & sel_keep) | ((rel_addr>>1) & ~sel_keep);
            bank     = sel_ba + { 2'd0, |(rel_addr & sel_ilv) };
        end

`ifdef SIMULATION
        always @(posedge clk) begin
            if( tbl_wr && ioctl_wr && ioctl_rom && !header ) begin
                $display("ERROR: %m data byte right after the header table. Needs two clock cycles in between");
                $finish;
            end
        end
`endif
    end
endgenerate

always @(posedge clk) begin
    if( use_ioctl_wr && use_ioctl_rom && !use_header ) begin
        if( is_prom ) begin
            prog_addr <= use_part_addr[SDRAMW-2:0];
            prom_we   <= 1;
            prog_we   <= 0;
            data_out  <= use_ioctl_dout;
            prog_mask <= nx_prog_mask;
        end else if( sdram_pending ) begin
            pend_addr <= nx_prog_addr;
            pend_data <= use_ioctl_dout;
            pend_mask <= nx_prog_mask;
            pend_ba   <= nx_prog_ba;
            pend_we   <= 1;
            prom_we   <= 0;
        end else if( prog_we && sdram_ack && pend_we ) begin
            prog_addr <= pend_addr;
            data_out  <= pend_data;
            prog_mask <= pend_mask;
            prog_ba   <= pend_ba;
            prog_we   <= 1;
            prom_we   <= 0;
            pend_addr <= nx_prog_addr;
            pend_data <= use_ioctl_dout;
            pend_mask <= nx_prog_mask;
            pend_ba   <= nx_prog_ba;
            pend_we   <= 1;
        end else begin
            prog_addr <= nx_prog_addr;
            data_out  <= use_ioctl_dout;
            prog_mask <= nx_prog_mask;
            prog_ba   <= nx_prog_ba;
            prom_we   <= 0;
            prog_we   <= 1;
        end
    end else begin
        if( sdram_ack ) begin
            if( pend_we ) begin
                prog_addr <= pend_addr;
                data_out  <= pend_data;
                prog_mask <= pend_mask;
                prog_ba   <= pend_ba;
                prog_we   <= 1;
                prom_we   <= 0;
                pend_we   <= 0;
            end else begin
                prog_we <= 0;
                prom_we <= 0;
            end
        end else if( !use_ioctl_rom ) begin
            if( prog_we ) begin
                prom_we <= 0;
            end else begin
                prog_we <= 0;
                prom_we <= 0;
                pend_we <= 0;
            end
        end
    end
end

endmodule
