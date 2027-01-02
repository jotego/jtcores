module rotation;

reg clk=0, vs=0, vbl=0, ll=0;
wire [31:0] base;
wire [28:0] addr;
wire [ 1:0] reader, writer;
reg  [ 1:0] latest, shown;
integer phase;

assign reader = base[24:23];
assign writer = addr[21:20];

always #5 clk=~clk;

screen_rotate uut(
    .CLK_VIDEO  ( clk   ),
    .CE_PIXEL   ( 1'b1  ),
    .VGA_VS     ( vs    ),
    .VGA_HS     ( 1'b0  ),
    .VGA_DE     ( 1'b0  ),
    .VGA_R      ( 8'd0  ),
    .VGA_G      ( 8'd0  ),
    .VGA_B      ( 8'd0  ),
    .rotate_ccw ( 1'b0  ),
    .no_rotate  ( 1'b0  ),
    .flip       ( 1'b0  ),
    .FB_VBL     ( vbl   ),
    .FB_LL      ( ll    ),
    .FB_BASE    ( base  ),
    .DDRAM_ADDR ( addr  ),
    .DDRAM_BUSY ( 1'b0  )
);

task automatic frame(input bit finish_frame, display_frame);
    reg [1:0] previous;
    begin
        previous = writer;
        if(finish_frame) latest = writer;
        if(display_frame) shown = ll ? {1'b0,~writer[0]} : latest;
        vs = finish_frame;
        vbl = display_frame;
        repeat(2) begin
            @(negedge clk);
            if(reader !== shown)
                $fatal(1,"VS=%b VBL=%b LL=%b displayed %d expected %d",vs,vbl,ll,reader,shown);
            if(!finish_frame && writer !== previous)
                $fatal(1,"Writer changed before VS");
            if(finish_frame && (ll ? writer !== {1'b0,~previous[0]} : writer == previous))
                $fatal(1,"Wrong write buffer after VS");
            if(!ll && (reader == writer || writer == 3))
                $fatal(1,"Invalid buffer pair %d/%d", reader, writer);
        end
        vs = 0;
        vbl = 0;
        @(negedge clk);
    end
endtask

initial begin
    @(negedge clk);
    frame(1,1);
    frame(0,1);
    frame(1,0);
    frame(0,1);
    frame(0,1);
    frame(1,0);
    frame(1,0);
    frame(0,1);
    frame(1,0);
    frame(1,1);
    frame(0,1);
    phase = 0;
    repeat(3000) begin
        phase = phase + 54878;
        if(phase>=60000) frame(1,0);
        frame(0,1);
        if(phase>=60000) phase = phase - 60000;
    end
    frame(1,0);
    ll = 1;
    frame(1,0);
    frame(0,1);
    frame(1,1);
    frame(0,1);
    ll = 0;
    latest = shown;
    frame(0,1);
    frame(1,1);
    $display("PASS rotation");
    $finish;
end

endmodule
