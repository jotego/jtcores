/* SPDX-License-Identifier: GPL-3.0-or-later */

module jtframe_mr_ss_ui(
    input             clk, rst, allow,
    input             modifier, start, right, left, down, up,
    input      [ 1:0] osd_slot,
    input             osd_save, osd_load,
    output     [ 1:0] slot,
    output            save, load,
    output reg        slot_changed
);

reg [1:0] previous_osd_slot, pad_slot;
reg [3:0] previous_chord;

wire [3:0] chord = {4{modifier}} & {start && up && !down, start && down && !up,
                                  !start && right && !left, !start && left && !right};
wire [3:0] pressed = chord & ~previous_chord;
wire       osd_changed = osd_slot != previous_osd_slot;

assign slot = osd_changed ? osd_slot : pad_slot;
assign save = osd_save || (allow && pressed[2] && !osd_load);
assign load = osd_load || (allow && pressed[3] && !osd_save);

always @(posedge clk) begin
    previous_osd_slot <= osd_slot;
    previous_chord    <= chord;
    slot_changed      <= 0;
    if(rst || osd_changed) begin
        pad_slot <= osd_slot;
    end else if(allow && |pressed[1:0] && !osd_save && !osd_load) begin
        pad_slot     <= pressed[1] ? pad_slot + 2'd1 : pad_slot - 2'd1;
        slot_changed <= 1;
    end
end

endmodule
