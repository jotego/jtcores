// SPDX-License-Identifier: GPL-3.0-or-later
module exact_hdmi_pair #(
    parameter real INPUT_PERIOD=20.0, MULTIPLY=21.625,
    parameter integer DIVIDE=1, SERIAL_DIVIDE=8,
    parameter bit DERIVED=0
)(
    input wire ref_clk, reset, power_down,
    output wire pixel, serial, locked
);
    wire feedback, feedback_in;

    generate
        if (DERIVED) begin : local_fb
            assign feedback_in = feedback;
        end else begin : global_fb
            BUFG fb(.I(feedback), .O(feedback_in));
        end
    endgenerate

    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"),
        .COMPENSATION(DERIVED ? "INTERNAL" : "ZHOLD"),
        .DIVCLK_DIVIDE(DIVIDE),
        .CLKFBOUT_MULT_F(MULTIPLY),
        .CLKIN1_PERIOD(INPUT_PERIOD),
        .CLKOUT0_DIVIDE_F(5.0*SERIAL_DIVIDE),
        .CLKOUT1_DIVIDE(SERIAL_DIVIDE)
    ) mmcm (
        .CLKIN1(ref_clk), .CLKIN2(1'b0), .CLKINSEL(1'b1),
        .CLKFBOUT(feedback), .CLKFBIN(feedback_in),
        .CLKOUT0(pixel), .CLKOUT1(serial), .LOCKED(locked),
        .PWRDWN(power_down), .RST(reset),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0)
    );
endmodule

module exact_hdmi_switch (
    input wire sys_clk, reset, power_down, request_exact,
    input wire standard_locked, exact_locked,
    output logic selected_exact = 1'b0,
    output wire output_ready
);
    // Keep the serializer in reset across both glitch-free clock switches.
    // 128 system clocks on either side leave time for both muxes to settle.
    (* ASYNC_REG = "TRUE" *) logic [1:0] lock_meta = 0, lock_sync = 0;
    logic [6:0] count = 0;
    logic [1:0] state = 0;
    wire want_exact = request_exact && lock_sync[1];
    wire ready = lock_sync[selected_exact];

    assign output_ready = !reset && !power_down && ready &&
                          state == 0 && selected_exact == want_exact;

    always @(posedge sys_clk) begin
        lock_meta <= {exact_locked, standard_locked};
        lock_sync <= lock_meta;
        if (reset || power_down) begin
            // Retain the selector while input clocks can be stopped.
            count <= 0;
            state <= 0;
        end else case (state)
            0: if (selected_exact != want_exact) begin count <= 0; state <= 1; end
            1: if (&count) begin
                selected_exact <= want_exact;
                count <= 0;
                state <= 2;
            end else count <= count + 1'b1;
            2: if (&count) begin count <= 0; state <= 0; end
               else count <= count + 1'b1;
            default: state <= 0;
        endcase
    end
endmodule
