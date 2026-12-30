// Behavioral model of the SEI0010BU 24-to-6-bit serializer boundary.
// The recovered external function is six parallel four-bit planes with a
// common load/shift direction. Internal custom-IC gates and package pins
// 34/35 remain unknown. The explicit reset is an FPGA initialization
// accommodation rather than a recovered package reset pin.
module sei0010bu(
  //p2 always set to 1
  input  clk,
  input  rst,
  input  cen,  //p3

  input  load, //p40
  input  rev,  //p38

  input  [23:0] rom_data, // six four-bit plane inputs

  output reg [5:0] color  // one serial output per plane
);

reg [3:0] pixel_0;
reg [3:0] pixel_1;
reg [3:0] pixel_2;
reg [3:0] pixel_3;
reg [3:0] pixel_4;
reg [3:0] pixel_5;

always @(posedge clk, posedge rst) begin
    if (rst) begin
        pixel_0 <= 4'h0;
        pixel_1 <= 4'h0;
        pixel_2 <= 4'h0;
        pixel_3 <= 4'h0;
        pixel_4 <= 4'h0;
        pixel_5 <= 4'h0;
        end
    else if (cen) begin
      if (load == 1'b1) begin
          pixel_0[3:0] <= rom_data[3:0];
          pixel_1[3:0] <= rom_data[7:4];
          pixel_2[3:0] <= rom_data[11:8];
          pixel_3[3:0] <= rom_data[15:12];
          pixel_4[3:0] <= rom_data[19:16];
          pixel_5[3:0] <= rom_data[23:20];
          end
      else if (rev == 1'b1) begin
          pixel_0 <= {pixel_0[2:0], 1'b0};
          pixel_1 <= {pixel_1[2:0], 1'b0};
          pixel_2 <= {pixel_2[2:0], 1'b0};
          pixel_3 <= {pixel_3[2:0], 1'b0};
          pixel_4 <= {pixel_4[2:0], 1'b0};
          pixel_5 <= {pixel_5[2:0], 1'b0};
          end
      else begin
          pixel_0 <= {1'b0, pixel_0[3:1]};
          pixel_1 <= {1'b0, pixel_1[3:1]};
          pixel_2 <= {1'b0, pixel_2[3:1]};
          pixel_3 <= {1'b0, pixel_3[3:1]};
          pixel_4 <= {1'b0, pixel_4[3:1]};
          pixel_5 <= {1'b0, pixel_5[3:1]};
          end
      end
end

always @(*) begin
    color = rev ? {pixel_5[3], pixel_4[3], pixel_3[3], pixel_2[3], pixel_1[3], pixel_0[3]} :
                  {pixel_5[0], pixel_4[0], pixel_3[0], pixel_2[0], pixel_1[0], pixel_0[0]};
end

endmodule
