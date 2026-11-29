/* SPDX-License-Identifier: GPL-3.0-or-later */

module jtcps1_hiscore #(parameter PROFILE=1)(
    input             clk, rst, rom, frame, running,
    input             header, ioctl_ram, ioctl_wr,
    input      [26:0] ioctl_addr,
    input      [ 7:0] ioctl_dout,
    output reg        enabled = 0,
    output reg [ 7:0] ioctl_din,
    output reg        upload_req,
    output            busreq,
    input             busack,
    output            ram_cs, ram_we,
    output reg [15:1] ram_addr,
    output     [15:0] ram_din,
    input      [15:0] ram_data,
    input             ram_ok
);

// MAME hiscore.dat defines the ranges and boot signatures. The one-byte
// captcommj signature at FF018D is already inside its first saved range.
localparam CAPTCOMM = PROFILE==1;
localparam [7:0] ID = PROFILE, LAST = CAPTCOMM ? 8'd201 : 8'd66;
localparam [15:0] LENGTH = CAPTCOMM ? 16'd404 : 16'd134;
localparam [26:0] PREFIX = 27'd128, PAYLOAD = PREFIX+27'd8;
localparam [26:0] END_ADDR = PAYLOAD+{11'd0,LENGTH};

// The first 128 bytes belong to the original EEPROM interface. The suffix
// is "HS", version, profile, length (big endian), CRC-16/CCITT, then RAM.
function [15:0] crc_byte(input [15:0] crc, input [7:0] value);
    integer bit_index;
    begin
        crc_byte = crc ^ {value,8'd0};
        for(bit_index=0; bit_index<8; bit_index=bit_index+1)
            crc_byte = (crc_byte << 1) ^ (crc_byte[15] ? 16'h1021 : 16'd0);
    end
endfunction

localparam [2:0] IDLE=0, ACQUIRE=1, GAP=2, READ=3, FINISH=4, WRITE=5;
reg [2:0] state;
reg [7:0] word_index;
reg [15:0] acquire_timer;
reg previous_frame, signature, initialized, restoring;
reg [15:0] sample_crc;
reg [15:0] previous_sample_crc;
reg previous_sample_valid;
reg published_bank, published_valid;
reg [15:0] published_crc;

reg [26:0] receive_next;
reg receive_valid;
reg [15:0] receive_crc, file_crc;
reg [7:0] receive_high;
reg previous_ioctl_ram;

wire [26:0] file_offset = ioctl_addr-PAYLOAD;
wire receive = enabled && ioctl_ram && ioctl_wr && ioctl_addr>=PREFIX && ioctl_addr<END_ADDR;
wire receive_payload = receive && ioctl_addr>=PAYLOAD;
wire capture_word = state==READ && ram_ok;
wire write_received = receive_payload && receive_valid && ioctl_addr==receive_next && ioctl_addr[0];
wire [15:0] buffer_data = write_received ? {receive_high,ioctl_dout} : ram_data;
wire [7:0] buffer_addr = write_received ? file_offset[8:1] : word_index;
wire [15:0] buffer0, buffer1, upload0, upload1;
wire [15:0] upload_word = published_bank ? upload1 : upload0;
wire [15:0] new_receive_crc = crc_byte(receive_crc,ioctl_dout);
wire stable_sample = previous_sample_valid && previous_sample_crc==sample_crc;

assign busreq = state!=IDLE;
assign ram_cs = state==READ || state==WRITE;
assign ram_we = state==WRITE;
assign ram_din = published_bank ? buffer1 : buffer0;

always @* begin
    if(CAPTCOMM)
        ram_addr = word_index<8'd200 ? {7'd0,word_index} : 15'h5461+{7'd0,word_index}-15'd200;
    else if(word_index<8'd5)
        ram_addr = 15'h31b4+{7'd0,word_index};
    else if(word_index<8'd65)
        ram_addr = 15'h3bec+{7'd0,word_index}-15'd5;
    else
        ram_addr = 15'h31ea+{7'd0,word_index}-15'd65;
end

wire signature_ok = CAPTCOMM ?
    ((word_index!=0   || ram_data[15:8]==8'h08) &&
     (word_index!=198 || ram_data[ 7:0]==8'h01) &&
     (word_index!=199 || ram_data[ 7:0]==8'h00) &&
     (word_index!=200 || ram_data[15:8]==8'h00) &&
     (word_index!=201 || ram_data[ 7:0]==8'h00)) :
    ((word_index!=0  || ram_data[15:8]==8'h00) &&
     (word_index!=4  || ram_data[ 7:0]==8'h00) &&
     (word_index!=5  || ram_data[15:8]==8'hff) &&
     (word_index!=64 || ram_data[ 7:0]==8'h10) &&
     (word_index!=65 || ram_data[15:8]==8'h00) &&
     (word_index!=66 || ram_data[ 7:0]==8'h00));

jtframe_dual_ram #(.DW(16),.AW(8)) u_buffer0(
    .clk0(clk), .addr0(buffer_addr), .data0(buffer_data), .q0(buffer0),
    .we0((write_received || capture_word) && published_bank),
    .clk1(clk), .addr1(file_offset[8:1]), .data1(16'd0), .q1(upload0), .we1(1'b0)
);

jtframe_dual_ram #(.DW(16),.AW(8)) u_buffer1(
    .clk0(clk), .addr0(buffer_addr), .data0(buffer_data), .q0(buffer1),
    .we0((write_received || capture_word) && !published_bank),
    .clk1(clk), .addr1(file_offset[8:1]), .data1(16'd0), .q1(upload1), .we1(1'b0)
);

always @* begin
    ioctl_din = 0;
    if(published_valid) case(ioctl_addr)
        PREFIX:       ioctl_din = "H";
        PREFIX+27'd1: ioctl_din = "S";
        PREFIX+27'd2: ioctl_din = 8'd1;
        PREFIX+27'd3: ioctl_din = ID;
        PREFIX+27'd4: ioctl_din = LENGTH[15:8];
        PREFIX+27'd5: ioctl_din = LENGTH[7:0];
        PREFIX+27'd6: ioctl_din = published_crc[15:8];
        PREFIX+27'd7: ioctl_din = published_crc[7:0];
        default: if(ioctl_addr>=PAYLOAD && ioctl_addr<END_ADDR)
            ioctl_din = ioctl_addr[0] ? upload_word[7:0] : upload_word[15:8];
    endcase
end

always @(posedge clk) begin
    if(header && ioctl_wr && ioctl_addr==63)
        enabled <= ioctl_dout==ID;

    previous_frame <= frame;
    previous_ioctl_ram <= ioctl_ram;
    upload_req <= 0;

    if(rom) begin
        published_bank <= 0;
        published_valid <= 0;
        published_crc <= 0;
        receive_valid <= 0;
    end else if(receive) begin
        receive_next <= ioctl_addr+1'd1;
        if(ioctl_addr==PREFIX) begin
            receive_valid <= ioctl_dout=="H";
            receive_crc <= 16'hffff;
        end else if(ioctl_addr!=receive_next) begin
            receive_valid <= 0;
        end else case(ioctl_addr)
            PREFIX+27'd1: receive_valid <= receive_valid && ioctl_dout=="S";
            PREFIX+27'd2: receive_valid <= receive_valid && ioctl_dout==8'd1;
            PREFIX+27'd3: receive_valid <= receive_valid && ioctl_dout==ID;
            PREFIX+27'd4: receive_valid <= receive_valid && ioctl_dout==LENGTH[15:8];
            PREFIX+27'd5: receive_valid <= receive_valid && ioctl_dout==LENGTH[7:0];
            PREFIX+27'd6: file_crc[15:8] <= ioctl_dout;
            PREFIX+27'd7: file_crc[ 7:0] <= ioctl_dout;
            default: begin
                receive_crc <= new_receive_crc;
                receive_high <= ioctl_dout;
                if(ioctl_addr==END_ADDR-1 && receive_valid && new_receive_crc==file_crc) begin
                    published_bank <= ~published_bank;
                    published_valid <= 1;
                    published_crc <= file_crc;
                end
            end
        endcase
    end else if(previous_ioctl_ram && !ioctl_ram) begin
        receive_valid <= 0;
    end else if(state==FINISH && !rst && !ioctl_ram && stable_sample &&
                (initialized || (signature && !published_valid))) begin
        if(!published_valid || sample_crc!=published_crc) begin
            upload_req <= published_valid;
            published_bank <= ~published_bank;
            published_valid <= 1;
            published_crc <= sample_crc;
        end
    end

    if(rst || rom || !enabled) begin
        state <= IDLE;
        initialized <= 0;
        previous_sample_valid <= 0;
    end else case(state)
        IDLE: if(frame && !previous_frame && running && !ioctl_ram) begin
            acquire_timer <= 0;
            state <= ACQUIRE;
        end
        ACQUIRE: begin
            acquire_timer <= acquire_timer+1'd1;
            if(busack) begin
                word_index <= 0;
                signature <= 1;
                sample_crc <= 16'hffff;
                restoring <= 0;
                state <= GAP;
            end else if(&acquire_timer || ioctl_ram) state <= IDLE;
        end
        GAP: state <= restoring ? WRITE : READ;
        READ: if(ram_ok) begin
            sample_crc <= crc_byte(crc_byte(sample_crc,ram_data[15:8]),ram_data[7:0]);
            signature <= signature && signature_ok;
            word_index <= word_index+1'd1;
            state <= word_index==LAST ? FINISH : GAP;
        end
        FINISH: begin
            state <= IDLE;
            // A single capture can land between writes to a score entry.
            previous_sample_valid <= !ioctl_ram && (initialized || signature);
            previous_sample_crc <= sample_crc;
            if(!ioctl_ram && !initialized && signature && stable_sample) begin
                if(published_valid) begin
                    previous_sample_valid <= 0;
                    word_index <= 0;
                    restoring <= 1;
                    state <= GAP;
                end else initialized <= 1;
            end
        end
        WRITE: if(ram_ok) begin
            word_index <= word_index+1'd1;
            state <= word_index==LAST ? IDLE : GAP;
            if(word_index==LAST) initialized <= 1;
        end
        default: state <= IDLE;
    endcase
end

endmodule
