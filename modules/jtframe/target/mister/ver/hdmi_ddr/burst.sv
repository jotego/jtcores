module burst #(parameter DW=64);

localparam BW=DW/8, AW=32-$clog2(BW);

reg clk=0, rst=1, stall=0, wr=0;
reg  [AW-1:0] addr;
reg  [ 7:0] count;
wire [AW-1:0] master_addr;
wire [ 7:0] master_count;
wire [BW-1:0] be;
wire        master_wr;
integer     accepted=0;

always #5 clk=~clk;

always @(posedge clk) if(master_wr && !stall) accepted <= accepted + 1;

f2sdram_safe_terminator #(.DATA_WIDTH(DW)) uut(
    .clk                 ( clk          ),
    .rst_req_sync        ( rst          ),
    .waitrequest_master  ( stall        ),
    .burstcount_master   ( master_count ),
    .address_master      ( master_addr  ),
    .write_master        ( master_wr    ),
    .byteenable_master   ( be           ),
    .readdatavalid_master( 1'b0         ),
    .readdata_master     ( '0           ),
    .burstcount_slave    ( count        ),
    .address_slave       ( addr         ),
    .read_slave          ( 1'b0         ),
    .writedata_slave     ( '0           ),
    .byteenable_slave    ( '1           ),
    .write_slave         ( wr           )
);

task automatic check_burst(input integer length, reset_at);
    integer start;
    begin
        start = accepted;
        addr = 'h1234;
        count = length;
        wr = 1;
        for(integer beat=1; beat<=length; beat++) begin
            stall = beat==length;
            rst = beat==reset_at;
            if(stall) begin
                repeat(4) begin
                    @(negedge clk);
                    if(!uut.state_write || !master_wr || accepted!=start+length-1)
                        $fatal(1,"Lost stalled beat, length=%d reset=%d",length,reset_at);
                    if(rst) begin
                        wr = 0;
                        addr = 0;
                        count = 0;
                    end
                end
                stall = 0;
            end
            #1;
            if(!master_wr || master_addr!='h1234 || master_count!=length)
                $fatal(1,"Lost burst address or request");
            if(be !== (wr ? '1 : '0)) $fatal(1,"Incorrect byte enables");
            @(negedge clk);
            if(rst) begin
                wr = 0;
                addr = 0;
                count = 0;
            end
        end
        wr = 0;
        rst = 0;
        repeat(3) @(negedge clk);
        if(master_wr || uut.state_write || accepted!=start+length)
            $fatal(1,"Incorrect burst completion, length=%d reset=%d",length,reset_at);
    end
endtask

initial begin
    @(negedge clk);
    rst = 0;
    @(negedge clk);
    check_burst(4,0);
    check_burst(4,2);
    check_burst(4,4);
    check_burst(1,1);
    check_burst(2,0);
    $display("PASS burst %0d",DW);
    $finish;
end

endmodule
