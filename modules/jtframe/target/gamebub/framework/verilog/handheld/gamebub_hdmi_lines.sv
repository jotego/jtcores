// SPDX-License-Identifier: GPL-3.0-or-later
// Native HDMI raster reader. LCD and standard HDMI use the normal frame store.
module gamebub_hdmi_lines #(
    parameter integer WIDTH = 256,
    parameter integer HEIGHT = 224,
    parameter integer BITS = 12,
    parameter integer X_BITS = $clog2(WIDTH),
    parameter integer Y_BITS = $clog2(HEIGHT)
) (
    input  wire                src_clk, src_reset, src_vblank, src_write,
    input  wire [X_BITS-1:0]   src_x,
    input  wire [Y_BITS-1:0]   src_y,
    input  wire [BITS-1:0]     src_pixel,
    input  wire                dst_clk, dst_reset, native_active,
    input  wire [9:0]          hdmi_x, hdmi_y, frame_height,
    input  wire                read_enable,
    input  wire [X_BITS-1:0]   read_x,
    input  wire [Y_BITS-1:0]   read_y,
    output wire [BITS-1:0]     pixel,
    output reg  [1:0]          v_adjust,
    output reg                 frame_ready
);
    localparam integer SLOT_BITS = 6;
    localparam integer SLOTS = 1 << SLOT_BITS;
    localparam integer SEQ_BITS = 12;
    localparam integer FRAME_BITS = 4;
    localparam integer TAG_BITS = FRAME_BITS + Y_BITS;
    localparam integer MAIL_BITS = FRAME_BITS + SEQ_BITS;
    localparam integer ROW_COUNT_BITS = $clog2(HEIGHT + 1);

    // Pack separately clocked RAM ports. A slot is published only after the
    // last pixel has been written. The tag also rejects a short source frame.
    (* ram_style = "block" *) reg [BITS-1:0] line_pixels [0:(SLOTS << X_BITS)-1];
    (* ram_style = "block" *) reg [TAG_BITS-1:0] line_tags [0:SLOTS-1];
    reg [SEQ_BITS-1:0] write_seq;
    reg [FRAME_BITS-1:0] write_frame;
    reg [ROW_COUNT_BITS-1:0] expected_row;
    reg saw_blank, prev_vblank;
    reg [MAIL_BITS-1:0] frame_mail;
    reg send_frame;
    wire ack_frame;
    wire [SLOT_BITS-1:0] write_slot = write_seq[SLOT_BITS-1:0];
    wire write_pixel = !src_reset && !src_vblank && src_write && saw_blank &&
        expected_row < ROW_COUNT_BITS'(HEIGHT) &&
        expected_row == ROW_COUNT_BITS'(src_y) && src_x <= X_BITS'(WIDTH-1);
    wire commit_line = write_pixel && src_x == X_BITS'(WIDTH-1);

    always @(posedge src_clk) begin
        if (write_pixel) line_pixels[{write_slot,src_x}] <= src_pixel;
        if (commit_line) line_tags[write_slot] <= {write_frame,src_y};
        if (src_reset) begin
            write_seq <= 0;
            write_frame <= 0;
            expected_row <= 0;
            saw_blank <= 0;
            prev_vblank <= 0;
            send_frame <= 0;
            frame_mail <= 0;
        end else begin
            prev_vblank <= src_vblank;
            if (src_vblank) begin
                saw_blank <= 1;
                expected_row <= 0;
                if (!prev_vblank) write_frame <= write_frame + 1'b1;
            end else if (commit_line) begin
                write_seq <= write_seq + 1'b1;
                expected_row <= expected_row + 1'b1;
            end

            if (send_frame) begin
                if (ack_frame) send_frame <= 0;
            end else if (!ack_frame && commit_line && src_y == 0) begin
                frame_mail <= {write_frame,write_seq};
                send_frame <= 1;
            end
        end
    end

    wire [SEQ_BITS-1:0] completed_seq;
    xpm_cdc_gray #(
        .WIDTH(SEQ_BITS), .DEST_SYNC_FF(3), .REG_OUTPUT(1), .SIM_ASSERT_CHK(0)
    ) sync_completed (
        .src_clk(src_clk), .src_in_bin(write_seq),
        .dest_clk(dst_clk), .dest_out_bin(completed_seq)
    );

    wire [MAIL_BITS-1:0] new_frame;
    wire new_frame_valid;
    xpm_cdc_handshake #(
        .WIDTH(MAIL_BITS), .DEST_EXT_HSK(0), .DEST_SYNC_FF(3), .SRC_SYNC_FF(3)
    ) sync_frame (
        .src_clk(src_clk), .src_in(frame_mail), .src_send(send_frame), .src_rcv(ack_frame),
        .dest_clk(dst_clk), .dest_out(new_frame), .dest_req(new_frame_valid), .dest_ack(1'b0)
    );

    reg [MAIL_BITS-1:0] pending_frame, display_frame;
    reg pending, pending_in_window;
    reg [1:0] pending_adjust;
    reg [1:0] settled_frames;
    reg raster_fixed, missed_frame;
    wire valid_frame = pending && pending_in_window;
    wire lost_lock = missed_frame && !valid_frame;
    wire [9:0] lines_to_wrap = frame_height - hdmi_y;
    // The scaler prefetches the next line near the end of the last porch line.
    wire prepare_frame = hdmi_x == 0 && lines_to_wrap == 1;
    always @(posedge dst_clk) begin
        if (dst_reset || !native_active) begin
            pending_frame <= 0;
            display_frame <= 0;
            pending <= 0;
            pending_in_window <= 0;
            pending_adjust <= 0;
            frame_ready <= 0;
            v_adjust <= 0;
            settled_frames <= 0;
            raster_fixed <= 0;
            missed_frame <= 0;
        end else begin
            if (prepare_frame) begin
                display_frame <= pending_frame;
                frame_ready <= valid_frame;
                missed_frame <= !valid_frame;
                // Hold VTotal once aligned. Allow phase correction again
                // after two consecutive missed or out-of-window frames.
                v_adjust <= pending && (!raster_fixed || lost_lock) ? pending_adjust : 2'd0;
                if (raster_fixed && lost_lock) begin
                    raster_fixed <= 0;
                    settled_frames <= 0;
                end else if (!raster_fixed) begin
                    if (valid_frame && pending_adjust == 0) begin
                        if (settled_frames == 2) raster_fixed <= 1;
                        else settled_frames <= settled_frames + 1'b1;
                    end else begin
                        settled_frames <= 0;
                    end
                end
                pending <= 0;
            end
            if (new_frame_valid) begin
                pending <= 1;
                pending_frame <= new_frame;
                // Aim for the first complete source row to precede visible
                // HDMI by about eight lines. Correct in the back porch only.
                pending_in_window <= lines_to_wrap >= 4 && lines_to_wrap <= 16;
                if (hdmi_y < (frame_height >> 1) || lines_to_wrap < 7)
                    pending_adjust <= 2'd1;
                else if (lines_to_wrap > 9)
                    pending_adjust <= 2'd2;
                else
                    pending_adjust <= 2'd0;
            end
        end
    end

    wire [SEQ_BITS-1:0] needed_seq = display_frame[SEQ_BITS-1:0] + SEQ_BITS'(read_y);
    wire [SEQ_BITS-1:0] age = completed_seq - needed_seq;
    wire [SLOT_BITS-1:0] read_slot = needed_seq[SLOT_BITS-1:0];
    // Leave two slots of margin for the in-flight write and CDC delay.
    wire can_read = !dst_reset && native_active && frame_ready && read_enable &&
                    age != 0 && age < SEQ_BITS'(SLOTS-1);
    reg [BITS-1:0] pixel_q;
    reg [TAG_BITS-1:0] read_tag, expected_tag;
    reg read_valid;
    always @(posedge dst_clk) begin
        read_valid <= can_read;
        if (can_read) begin
            pixel_q <= line_pixels[{read_slot,read_x}];
            read_tag <= line_tags[read_slot];
            expected_tag <= {display_frame[MAIL_BITS-1:SEQ_BITS],read_y};
        end
    end
    assign pixel = read_valid && read_tag == expected_tag ? pixel_q : {BITS{1'b0}};
endmodule
