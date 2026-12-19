/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

// PC090OJ object (sprite) generator (256 sprites x 16x16x4bpp)

module jtrastan_obj(
    input           rst,
    input           clk,
    input           pxl_cen,

    input           HS,
    input           flip,
    input    [8:0]  hdump,
    input    [8:0]  vrender,

    input           obj_cs,
    input   [12:1]  main_addr,
    input   [ 0:0]  main_dout,
    input   [ 0:0]  main_dsn,
    input           main_rnw,

    output   [12:1] ram_addr,
    input    [15:0] ram_data,
    output          dtackn,

    output   [19:2] rom_addr,
    input    [31:0] rom_data,
    output          rom_cs,
    input           rom_ok,
    input    [ 7:0] debug_bus,
    output   [ 7:0] pxl
);

wire [15:0] scan_dout;
wire [19:2] draw_addr;
wire [31:0] sorted;
wire [ 8:0] draw_xpos;
wire        draw_vflip, dr_busy;
reg  [15:0] attr, ypos, xpos, code;
reg         HSl;
reg  [ 7:0] obj_cnt;
reg         done;
wire        last_obj;
wire        inzone;
reg         dr_start;
reg  [ 2:0] scan_st;
reg  [ 1:0] scan_cnt;
wire [ 8:0] ydiff;
reg         ctrl_flip, ctrl_en;
wire        eff_flip;

assign eff_flip   = ctrl_en ? ctrl_flip : flip;
assign last_obj   = obj_cnt==8'd0;
assign ram_addr   = {2'b0, obj_cnt, scan_cnt};
assign scan_dout  = ram_data;
assign dtackn     = 1'b1;

wire [8:0] yeff   = eff_flip ? 9'd240 - ypos[8:0]      : ypos[8:0];
wire [8:0] xeff   = eff_flip ? 9'd304 - xpos[8:0]      : xpos[8:0];
wire [8:0] ny_eff = eff_flip ? 9'd240 - scan_dout[8:0] : scan_dout[8:0];
wire [8:0] ny_diff= ny_eff - (vrender - 9'd8);

assign ydiff      = yeff - (vrender - 9'd8);
assign inzone     = ny_diff < 9'd16;
assign draw_xpos  = xeff + 9'd13;
assign draw_vflip = ~(attr[15]^eff_flip);
assign rom_addr   = { draw_addr[19:7], draw_addr[5:2], draw_addr[6] };
assign sorted     = { rom_data[27:24], rom_data[31:28],
                      rom_data[19:16], rom_data[23:20],
                      rom_data[11: 8], rom_data[15:12],
                      rom_data[ 3: 0], rom_data[ 7: 4] };

// PC090OJ internal flip control register at word offset 0xDFF (0xD01BFE)
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        ctrl_flip <= 1'b0;
        ctrl_en   <= 1'b0;
    end else if( obj_cs && !main_rnw && !main_dsn[0] && main_addr[12:1] == 12'hDFF ) begin
        ctrl_flip <= ~main_dout[0];
        ctrl_en   <= 1'b1;
    end
end

// OAM scanner: 2-cycle ypos pre-check per skipped sprite with HS overrun resync
always @(posedge clk, posedge rst) begin
    if( rst ) begin
        scan_st  <= 3'd0;
        scan_cnt <= 2'd0;
        obj_cnt  <= 8'd0;
        HSl      <= 1'b0;
        done     <= 1'b0;
        dr_start <= 1'b0;
        attr     <= 16'd0;
        ypos     <= 16'd0;
        code     <= 16'd0;
        xpos     <= 16'd0;
    end else begin
        HSl      <= HS;
        dr_start <= 1'b0;

        if( !HS && HSl ) begin
            obj_cnt  <= 8'hFF;
            scan_cnt <= 2'd1;
            scan_st  <= 3'd1;
            done     <= 1'b0;
        end else begin
            case( scan_st )
                3'd0: ;
                3'd1: begin
                    scan_cnt <= 2'd0;
                    scan_st  <= 3'd2;
                end
                3'd2: begin
                    if( !inzone ) begin
                        if( last_obj ) begin
                            scan_st <= 3'd0;
                        end else begin
                            obj_cnt  <= obj_cnt - 8'd1;
                            scan_cnt <= 2'd1;
                            scan_st  <= 3'd1;
                        end
                    end else begin
                        ypos     <= scan_dout;
                        scan_cnt <= 2'd2;
                        scan_st  <= 3'd3;
                    end
                end
                3'd3: begin
                    attr     <= scan_dout;
                    scan_cnt <= 2'd3;
                    scan_st  <= 3'd4;
                end
                3'd4: begin
                    code     <= scan_dout;
                    done     <= last_obj;
                    obj_cnt  <= obj_cnt - 8'd1;
                    scan_cnt <= 2'd1;
                    scan_st  <= 3'd5;
                end
                3'd5: begin
                    xpos     <= scan_dout;
                    scan_st  <= 3'd6;
                end
                3'd6: begin
                    if( HS ) begin
                        scan_st <= 3'd0;
                    end else if( !dr_busy ) begin
                        dr_start <= 1'b1;
                        scan_cnt <= 2'd1;
                        scan_st  <= done ? 3'd0 : 3'd1;
                    end
                end
                default: scan_st <= 3'd0;
            endcase
        end
    end
end

jtframe_objdraw #(
    .CW     ( 13 ),
    .PW     (  8 ),
    .HJUMP  (  0 ),
    .HFIX   (  0 ),
    .LATCH  (  1 ),
    .PACKED (  1 )
) u_draw(
    .rst      ( rst              ),
    .clk      ( clk              ),
    .pxl_cen  ( pxl_cen          ),
    .hs       ( HS               ),
    .flip     ( 1'b0             ),
    .hdump    ( hdump            ),

    .draw     ( dr_start & ~HS   ),
    .busy     ( dr_busy          ),
    .code     ( code[12:0]       ),
    .xpos     ( draw_xpos        ),
    .ysub     ( ydiff[3:0]       ),
    .hzoom    ( 6'd0             ),
    .hz_keep  ( 1'b0             ),
    .hflip    ( attr[14]^eff_flip),
    .vflip    ( draw_vflip       ),
    .pal      ( attr[3:0]        ),

    .rom_addr ( draw_addr        ),
    .rom_cs   ( rom_cs           ),
    .rom_ok   ( rom_ok           ),
    .rom_data ( sorted           ),
    .pxl      ( pxl              )
);

endmodule
