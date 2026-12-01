/*  This file is part of JTCORES. GPLv3. See jtosman_game.v header.
    Author: Andrea Bogazzi.

    deco56 tile-gfx decrypt-at-fetch adapter. Sits between one jtcninja_deco16
    (cninja DECO16IC renderer, 32-bit rom bus = 8px x 4 planes) and a 16-bit
    SDRAM port holding the deco56-ENCRYPTED tiles in load order. Per render word
    it issues TWO 16-bit reads (the two plane-pairs, 0x80000 decwords apart =
    the RGN_FRAC(1,2) half boundary), decrypts each, and assembles the 32-bit
    word jtcninja_deco16 expects.

    The deco56 transform (address/xor/swap tables + deco_consts.vh masks) is the
    SAME static chip decrypt for every deco56 game — taken verbatim from the
    proven nslasher gfxdec (bit-exact vs MAME decocrpt.cpp deco56_decrypt_gfx).
    Osman-specific is only the W (decword index) derivation from jtcninja_deco16's
    rom_addr and the final plane packing — tuned vs the real MAME screen.
        W        = rom_addr                                    (32-bit render-word index)
        a        = { W[18:11], address_table[W[10:0]] }        (encrypted source decword)
        decword  = BITSWAP16( E ^ xor_masks[xor_table[a&0x7ff]], swap_patterns[swap_table[W&0x7ff]] )
        rom_data = { byteswap(decword(W|0x80000)), byteswap(decword(W)) }
*/
module jtosman_gfxdec(
    input             rst,
    input             clk,
    input             wc,
    input             tile1mb, // header: 1MB tile region (FRAC halves 0x40000 decwords apart; 0=2MB, 0x80000)
    // jtcninja_deco16 gfx ROM bus (32-bit = 8px x 4 planes; BANKW=2 -> 19-bit render addr)
    input             rom_cs,
    input      [20:2] rom_addr,
    output reg [31:0] rom_data,
    output reg        rom_ok,
    // 16-bit SDRAM port (encrypted tiles, load order)
    output reg        sdr_cs,
    output reg [20:1] sdr_addr,
    output     [10:0] key_addr,
    input      [10:0] physical_addr,
    input      [15:0] decrypted_data,
    input             sdr_ok
);

wire [18:0] W = rom_addr;
reg  [18:0] Wl;

reg [15:0] dec1;
localparam IDLE=3'd0, RD1=3'd1, GAP=3'd2, RD2=3'd3, HOLD=3'd4;
reg [2:0] st;

assign key_addr = st == IDLE ? W[10:0] : Wl[10:0];

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        st<=IDLE; sdr_cs<=0; rom_ok<=0; rom_data<=0; sdr_addr<=0; Wl<=0; dec1<=0;
    end else begin
        case(st)
            IDLE: begin
                rom_ok <= 0;
                if( rom_cs ) begin
                    Wl     <= W;
                    st     <= RD1;
                    sdr_cs <= 0;           // addr/selects settle from Wl next clk
                end
            end
            RD1: begin                     // read decword W = FRAC(0,2) = planes 2,3 (high 16)
                sdr_cs   <= 1;
                sdr_addr <= wc ? {3'd0,Wl[16:11],physical_addr} : tile1mb ? { 2'd0, Wl[17:11], physical_addr } : { 1'b0, Wl[18:11], physical_addr };
                if( sdr_cs && sdr_ok ) begin
                    dec1   <= decrypted_data;
                    sdr_cs <= 0;
                    st     <= GAP;
                end
            end
            GAP: begin
                sdr_cs   <= 1;
                // FRAC(1,2) = planes 0,1 (low 16): W|0x80000, or W|0x40000 on the 1MB joemacr region
                sdr_addr <= wc ? {3'd1,Wl[16:11],physical_addr} : tile1mb ? { 2'd1, Wl[17:11], physical_addr } : { 1'b1, Wl[18:11], physical_addr };
                st       <= RD2;
            end
            RD2: begin                     // read decword W|0x80000
                if( sdr_cs && sdr_ok ) begin
                    rom_data <= {decrypted_data, dec1};
                    rom_ok   <= 1;
                    sdr_cs   <= 0;
                    st       <= HOLD;
                end
            end
            HOLD: begin                    // hold rom_ok until jtcninja_deco16 drops rom_cs
                if( !rom_cs ) begin rom_ok <= 0; st <= IDLE; end
            end
            default: st <= IDLE;
        endcase
    end
end

endmodule
