/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 15-12-2026 */

module jtliblra_obj(
    input             rst, clk, pxl_cen, hinit, flip,
    input      [ 8:0] h, vrender,
    output     [12:0] ram_addr,
    input      [ 7:0] ram_data,
    output reg [13:2] rom_addr,
    output reg        rom_cs,
    input             rom_ok,
    input      [31:0] rom_data,
    output     [ 8:0] lut_addr,
    input      [ 7:0] lut_data,
    output     [ 7:0] pxl
);

wire [8:0] scan_y, scan_addr;
wire [2:0] step;
wire scan_cen, issue, half;
reg [7:0] code, ypos, xlo, xhi;
reg [5:0] palette;
reg [3:0] flags;
wire wide = flags[2];
wire tall = flags[3];
wire fx = flags[0]^flip;
wire fy = flags[1]^flip;
wire [8:0] row = scan_y+{1'b0,ypos}-(tall ? 9'd201 : 9'd217);
wire [8:0] xpos = {xhi[0],xlo}-9'd71+{4'd0,half,4'd0};
wire visible = xpos<9'd288 || xpos>=9'd497;
wire [7:0] tile = {code[7:2],tall ? row[4]^fy : code[1],wide ? half^fx : code[0]};
wire in_zone = scan_y<224 && row<(tall ? 9'd32 : 9'd16) && xhi<=1;

reg ready, discard, req_fx, draw_fx;
reg [8:0] req_x;
reg [5:0] req_pal, draw_pal;
reg [31:0] fetched, pixels;
wire busy, draw_cs, wr;
wire launch = ready && !busy;
wire [7:2] draw_addr;
wire [8:0] dst;
wire [7:0] index;
wire [15:0] pair = draw_addr[6] ? pixels[31:16] : pixels[15:0];
wire [15:0] planes;
reg [8:0] wr_addr;
reg wr_en;

assign ram_addr = {step[2:1]+2'd1,4'hf,scan_addr[8:3],step[0]};
assign lut_addr = {1'b1,index};

jtframe_objscan #(
    .OBJW  ( 6 ),
    .STW   ( 3 ),
    .HREPW ( 1 )
) u_scan(
    .clk       ( clk                          ),
    .hs        ( hinit                        ),
    .blankn    ( !rst                         ),
    .vrender   ( vrender                      ),
    .vlatch    ( scan_y                       ),
    .cen       ( scan_cen                     ),
    .draw_step ( step==6 && in_zone           ),
    .skip      ( step==6 && !in_zone          ),
    .inzone    ( in_zone                      ),
    .hsize     ( wide                         ),
    .haddr     (                              ),
    .hsub      ( half                         ),
    .hcnt_nx   (                              ),
    .hflip     ( fx                           ),
    .dr_busy   ( step==6 && (rom_cs || ready) ),
    .dr_draw   ( issue                        ),
    .addr      ( scan_addr                    ),
    .step      ( step                         )
);

always @(posedge clk) if( scan_cen ) begin
    case( step )
        0: code    <= ram_data;
        1: palette <= ram_data[5:0];
        2: ypos    <= ram_data;
        3: xlo     <= ram_data;
        4: flags   <= ram_data[3:0];
        5: xhi     <= ram_data;
        default:;
    endcase
end

always @(posedge clk) begin
    if( rst ) begin
        rom_cs  <= 0;
        ready   <= 0;
        discard <= 0;
    end else begin
        if( rom_cs && rom_ok ) begin
            rom_cs  <= 0;
            fetched <= rom_data;
            ready   <= !discard;
            discard <= 0;
        end
        if( launch ) begin
            ready    <= 0;
            draw_fx  <= req_fx;
            draw_pal <= req_pal;
            pixels   <= fetched;
        end
        if( hinit ) begin
            ready   <= 0;
            discard <= rom_cs && !rom_ok;
        end else if( issue && !scan_cen && visible ) begin
            rom_addr <= {tile,row[3:0]^{4{fy}}};
            rom_cs   <= 1;
            req_x    <= xpos;
            req_fx   <= fx;
            req_pal  <= palette;
        end
    end
end

genvar p;
generate for(p=0;p<4;p=p+1) begin : unpack
    assign planes[p]    = pair[3-p];
    assign planes[p+4]  = pair[11-p];
    assign planes[p+8]  = pair[7-p];
    assign planes[p+12] = pair[15-p];
end endgenerate

jtframe_draw #(
    .CW  ( 1 ),
    .PW  ( 8 ),
    .BPP ( 2 )
) u_draw(
    .rst      ( rst || hinit            ),
    .clk      ( clk                     ),
    .draw     ( launch                  ),
    .busy     ( busy                    ),
    .code     ( 1'b0                    ),
    .xpos     ( req_x                   ),
    .ysub     ( 4'd0                    ),
    .trunc    ( 2'd0                    ),
    .hzoom    ( 6'd0                    ),
    .hz_keep  ( 1'b0                    ),
    .hflip    ( busy ? draw_fx : req_fx ),
    .vflip    ( 1'b0                    ),
    .pal      ( draw_pal                ),
    .rom_addr ( draw_addr               ),
    .rom_cs   ( draw_cs                 ),
    .rom_ok   ( draw_cs                 ),
    .rom_data ( planes                  ),
    .buf_addr ( dst                     ),
    .buf_we   ( wr                      ),
    .buf_din  ( index                   )
);

always @(posedge clk) begin
    wr_addr <= dst;
    wr_en   <= wr && dst<288 && !rst && !hinit;
end

jtframe_obj_buffer #(
    .ALPHAW ( 8   ),
    .ALPHA  ( 255 )
) u_line(
    .clk     ( clk      ),
    .LHBL    ( !hinit   ),
    .flip    ( 1'b0     ),
    .wr_data ( lut_data ),
    .wr_addr ( wr_addr  ),
    .we      ( wr_en    ),
    .rd_addr ( h        ),
    .rd      ( pxl_cen  ),
    .rd_data ( pxl      )
);

endmodule
