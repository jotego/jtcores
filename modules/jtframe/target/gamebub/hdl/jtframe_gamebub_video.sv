// SPDX-License-Identifier: GPL-3.0-or-later
// Convert the arcade blanking levels into Game Bub framebuffer events.
// Several boards leave vertical blank on the same edge that starts HBL.
// Only a row that actually delivered pixels may advance framebuffer Y.
module jtframe_gamebub_video #(
    parameter WIDTH=320, HEIGHT=224
)(
    input wire clk, rst, pxl_cen, LHBL, LVBL, keep_pixel,
    output wire video_dataEnable, video_hblank, video_vblank
);
reg synced=0, end_frame;
reg [$clog2(WIDTH+1)-1:0] x;
reg [$clog2(HEIGHT+1)-1:0] y;

// JTFRAME asserts game reset on the falling edge. Use the registered
// sync state to give the display RAM write enables a full clock cycle.
assign video_dataEnable = synced && pxl_cen && LHBL && LVBL &&
                          keep_pixel && x < WIDTH && y < HEIGHT;
assign video_hblank = synced && (!LHBL || !LVBL) && x != 0;
assign video_vblank = !synced || end_frame;

always @(posedge clk) begin
    if (rst) begin
        x <= 0;
        y <= 0;
        synced <= 0;
        end_frame <= 0;
    end else begin
        // Publish the page one clock after the last line event.
        end_frame <= !LVBL && (y != 0 || x != 0);
        if (!LVBL) begin
            synced <= 1;
            x <= 0;
            y <= 0;
        end else if (video_hblank) begin
            x <= 0;
            y <= y + 1'd1;
        end else if (video_dataEnable) begin
            x <= x + 1'd1;
        end
    end
end
endmodule
