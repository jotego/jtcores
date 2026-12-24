/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_obj_ref(
    input             rst, clk, pxl_cen,
    input      [ 8:0] h, v,
    input      [ 7:0] ly,
    input             flip, step_inhibit,
    input             list_we,
    input      [ 9:0] list_addr,
    input      [ 7:0] list_data,
    output     [16:0] rom_addr,
    input      [ 7:0] rom_data,
    output     [ 7:0] vl
);

reg         run, draw, row_sel, swap, ld1;
reg  [ 6:0] record;
reg  [ 2:0] slot;
reg  [ 7:0] dc, ypos, xpos, attr, y;
reg  [ 8:0] x;
reg  [ 9:0] code;
reg  [ 3:0] color;
reg         x_rev, y_rev;
wire [ 7:0] entry, da, db;
wire [ 3:0] px, cs_n;
wire [ 1:0] we, drive;
wire [12:0] pair_addr;
wire        fx;
wire        v_in   = v >= 9'd500 || v < 9'd272;
wire        window = h >= 9'd138 && h < 9'd266;
wire        load_x = dc[3:0] == 1;
wire        keep   = !(x[0] && row_sel && !window);
wire [14:0] addr   = {~&cs_n[3:2], ~(cs_n[3] & cs_n[1]), pair_addr};
wire [ 7:0] data   = |drive ? {color,px} : 8'hff;

jtframe_ram #(.AW(10)) u_list(
    .clk  ( clk                                  ),
    .cen  ( 1'b1                                 ),
    .addr ( list_we ? list_addr : {record, slot} ),
    .data ( list_data                            ),
    .we   ( list_we                              ),
    .q    ( entry                                )
);

always @(posedge clk) begin
    if (rst) begin
        run     <= 0;
        draw    <= 0;
        row_sel <= 0;
        dc      <= 0;
        x       <= 0;
        y       <= 0;
    end else if (pxl_cen) begin
        if (h == 9'd135 && (v == 9'd500 || v == 9'd272)) run <= v_in;
        if (h == 9'd137) begin
            draw    <= run;
            row_sel <= v >= 9'd272 && v < 9'd496;
        end
        dc <= run ? dc + 8'd1 : 8'd0;
        if (row_sel && window) x <= 0;
        else if (load_x)       x <= {~attr[0], xpos};
        else                   x <= x + 9'd1;
        if (load_x) y <= dc == 1 ? ypos : y + 8'd1;
    end
end

always @(posedge clk) begin
    if (rst || !v_in) begin
        record <= 7'h20;
        slot   <= 3;
    end else if (pxl_cen && h[0]) begin
        if (dc == 8'hf7 && !step_inhibit) begin
            record <= record + 7'd1;
            slot   <= 3;
        end else if (slot != 7) slot <= slot + 3'd1;
    end
end

always @(posedge clk) begin
    if (rst) begin
        ypos  <= 0;
        xpos  <= 0;
        attr  <= 0;
        code  <= 0;
        color <= 0;
        x_rev <= 0;
        y_rev <= 0;
        swap  <= 0;
        ld1   <= 0;
    end else if (pxl_cen && h[0] && v_in) begin
        case (slot)
            3: ypos <= entry;
            4: xpos <= entry;
            5: attr <= entry;
            6: begin
                code  <= {attr[7:6], entry};
                x_rev <= attr[4];
                y_rev <= attr[5];
            end
            7: begin
                color <= entry[3:0];
                swap  <= x_rev;
                ld1   <= attr[1];
            end
            default:;
        endcase
    end
end

jtargus_objrom u_rom(
    .rst      ( rst              ),
    .clk      ( clk              ),
    .byte_cen ( pxl_cen && dc[0] ),
    .code     ( code             ),
    .dc       ( dc               ),
    .x_rev    ( x_rev            ),
    .y_rev    ( y_rev            ),
    .swap     ( swap             ),
    .rom_addr ( rom_addr         ),
    .rom_data ( rom_data         ),
    .px       ( px               )
);

jtargus_objaddr u_addr(
    .x          ( x[7:0]  ),
    .draw_y     ( y       ),
    .read_y     ( ly      ),
    .row_sel    ( row_sel ),
    .flip       ( flip    ),
    .fx         ( fx      ),
    .addr       ( pair_addr ),
    .cs_n       ( cs_n    ),
    .pixel_half (         )
);

jtargus_objpair u_pair(
    .rst     ( rst         ),
    .clk     ( clk         ),
    .cen     ( 1'b1        ),
    .x0      ( x[0]        ),
    .fx      ( fx          ),
    .pos_clk ( 1'b0        ),
    .inhibit ( !draw       ),
    .keep    ( keep        ),
    .qualify ( x[8] && ld1 ),
    .px      ( px          ),
    .da      ( da          ),
    .db      ( db          ),
    .vl      ( vl          ),
    .drive   ( drive       ),
    .we      ( we          )
);

generate
    genvar i;
    for (i=0; i<2; i=i+1) begin : bank
        wire [7:0] q;
        jtframe_ram #(.AW(15)) u_ram(
            .clk  ( clk                  ),
            .cen  ( 1'b1                 ),
            .addr ( addr                 ),
            .data ( data                 ),
            .we   ( !rst && pxl_cen && we[i] ),
            .q    ( q                    )
        );
        if (i==0) assign da = q;
        else      assign db = q;
    end
endgenerate

endmodule
