/* SPDX-License-Identifier: GPL-3.0-or-later */

// One outstanding word transfer. The requester holds its address and data
// until ack, including the round trip through the two synchronizers.
module jtcps1_ss_cdc(
    input             clk, rst, req,
    output            ack,
    output     [15:0] dout,
    input             clk_slow, rst_slow,
    output            slow_req,
    input      [15:0] slow_dout
);

reg request, response, sampled;
reg [15:0] data;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg [1:0] ack_sync, req_sync;

assign ack      = request && ack_sync[1];
assign slow_req = req_sync[1] && !response;
assign dout     = data;

always @(posedge clk) begin
    if(rst) begin
        request  <= 0;
        ack_sync <= 0;
    end else begin
        ack_sync <= {ack_sync[0], response};
        if(ack) request <= 0;
        else if(!request && !ack_sync[1]) request <= req;
    end
end

always @(posedge clk_slow) begin
    if(rst_slow) begin
        req_sync <= 0;
        response <= 0;
        sampled  <= 0;
    end else begin
        req_sync <= {req_sync[0], request};
        if(!req_sync[1]) begin
            response <= 0;
            sampled  <= 0;
        end else if(!response) begin
            sampled <= 1;
            if(sampled) begin
                data     <= slow_dout;
                response <= 1;
            end
        end
    end
end

endmodule
