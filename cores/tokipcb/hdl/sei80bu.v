////////// sei80bu  ///////////////////////////////
//
// The fixed Z80 EPROM 8.m3 passes through this address-dependent decryptor;
// bank EPROM 7.m7 bypasses it. z80_m1 selects opcode rather than data decoding.
// The board sound clock derives from the 14.31818 MHz crystal.
//
module sei80bu(
  input             clk, // 48 MHz FPGA master clock
  input             N1H, // retained schematic input; unused by this RTL
  input             N6M, // retained schematic input; unused by this RTL
  input      [15:0] z80_rom_addr,
  input       [7:0] z80_rom_data,
  input             z80_m1, // active-high RTL form of physical /M1

  input             z80_rom_cs_n,

  output reg  [7:0] decrypt_rom_data,
  //output reg      decrypt_rom_ok,
  input             oki_cen,
  output            PRCLK1,
  output            CLK_3_6
);

///////// Z80 CLOCK /////////////////////////////
//
// Approximate the board's 3.579545 MHz clock from the fixed 48 MHz master.
// Keep the tested fraction and free-running phase of the retired JTFrame
// divider: the board's sound crystal does not restart on game reset.
wire [1:0] snd_cen;
assign CLK_3_6 = snd_cen[0];

jtframe_frac_cen #(.W(2), .WC(16)) u_fmcen(
    .rst ( 1'b0       ),
    .clk ( clk        ),
    .n   ( 16'd3758   ),
    .m   ( 16'd50393  ),
    .cen ( snd_cen    ),
    .cenb(            )
);

assign PRCLK1 = oki_cen;
  reg [7:0] decrypted_next;

  always @* begin
    decrypted_next = z80_rom_data;

    // Bit 7 et 6
    decrypted_next[(z80_m1 && (z80_rom_addr[11] & ~z80_rom_addr[6])) ? 6 : 7] =
        (z80_rom_addr[9] & z80_rom_addr[8]) ? z80_rom_data[7] ^ 1'b1 : z80_rom_data[7];

    decrypted_next[(z80_m1 && (z80_rom_addr[11] & ~z80_rom_addr[6])) ? 7 : 6] =
        (z80_rom_addr[11] & z80_rom_addr[4] & z80_rom_addr[1]) ? z80_rom_data[6] ^ 1'b1 : z80_rom_data[6];

    // Bit 5 et 4
    decrypted_next[(z80_m1 && (z80_rom_addr[12] & z80_rom_addr[9])) ? 4 : 5] =
        (z80_m1 && (~z80_rom_addr[13] & z80_rom_addr[12])) ? z80_rom_data[5] ^ 1'b1 : z80_rom_data[5];

    decrypted_next[(z80_m1 && (z80_rom_addr[12] & z80_rom_addr[9])) ? 5 : 4] =
        (z80_m1 && (~z80_rom_addr[6] & z80_rom_addr[1])) ? z80_rom_data[4] ^ 1'b1 : z80_rom_data[4];

    // Bit 3 et 2
    decrypted_next[z80_rom_addr[8] & z80_rom_addr[4] ? 2 : 3] =
        (z80_m1 && (~z80_rom_addr[12] & z80_rom_addr[2])) ? z80_rom_data[3] ^ 1'b1 : z80_rom_data[3];

    decrypted_next[z80_rom_addr[8] & z80_rom_addr[4] ? 3 : 2] =
        (z80_rom_addr[11] & ~z80_rom_addr[8] & z80_rom_addr[1]) ? z80_rom_data[2] ^ 1'b1 : z80_rom_data[2];

    // Bit 1 et 0
    decrypted_next[(z80_rom_addr[13] & z80_rom_addr[4]) ? 0 : 1] =
        (z80_rom_addr[13] & ~z80_rom_addr[6] & z80_rom_addr[4]) ? z80_rom_data[1] ^ 1'b1 : z80_rom_data[1];

    decrypted_next[(z80_rom_addr[13] & z80_rom_addr[4]) ? 1 : 0] =
        (~z80_rom_addr[11] & z80_rom_addr[9] & z80_rom_addr[2]) ? z80_rom_data[0] ^ 1'b1 : z80_rom_data[0];
  end

  always @(posedge clk) begin
      if (!z80_rom_cs_n) begin
        decrypt_rom_data <= decrypted_next;
    end
  //end
end

endmodule
