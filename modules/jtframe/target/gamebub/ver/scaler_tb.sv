// SPDX-License-Identifier: GPL-3.0-or-later
// Check the generated Rev 4 scaler against exact integer division.
module scaler_tb #(
    parameter integer WIDTH=384, HEIGHT=224, ARX=4, ARY=3, LATENCY=3
);
    bit clock, reset, io_hdmi, io_integer, io_vblank;
    bit [9:0] io_x, io_y;
    wire io_visible, io_read, io_lineBufferCompatible;
    wire [$clog2(WIDTH)-1:0] io_sourceX;
    wire [$clog2(HEIGHT)-1:0] io_sourceY;
    wire [$clog2(WIDTH*HEIGHT)-1:0] io_address;

    // firtool removes the unused read strobe from BRAM-only builds.
    // The external SRAM controller requires this strobe at latency 4.
    GameBubScaler dut(.*);

    task automatic tick;
        #1 clock=1;
        #1 clock=0;
    endtask

    task automatic scan(input bit hdmi, integer_mode);
        integer w,h,left,top,dx,dy,addr,n,scale;
        bit active,fetch;
        begin
            io_hdmi=hdmi;
            io_integer=integer_mode;
            io_vblank=1;
            tick();
            io_vblank=0;
            // A new request must not affect any pixel of this frame.
            io_integer=!integer_mode;
            scale=WIDTH<=360 && HEIGHT<=240 ? 2 : 1;
            w=integer_mode ? WIDTH*scale : (480*ARX/ARY<720 ? 480*ARX/ARY : 720);
            h=integer_mode ? HEIGHT*scale : (720*ARY/ARX<480 ? 720*ARY/ARX : 480);
`ifdef TEST_HDMI_LINE_BUFFER
            if (hdmi && io_lineBufferCompatible !== (h >= 2*HEIGHT))
                $fatal(1,"Incorrect HDMI line-buffer compatibility for Integer=%b",integer_mode);
`endif
            left=(hdmi ? 0 : 12)+(720-w)/2;
            top=(480-h)/2;
            n=0;
            for (integer y=-LATENCY;y<480;y++) begin
                tick();
                for (integer x=-LATENCY;x<(hdmi ? 720 : 800);x++) begin
                    io_x=x;
                    io_y=y;
                    #1;
                    active=x>=left && x<left+w && y>=top && y<top+h;
                    dx=x-left+(hdmi ? LATENCY : 0);
                    dy=y-top+(hdmi ? 0 : LATENCY);
                    fetch=dx>=0 && dx<w && dy>=0 && dy<h;
                    addr=fetch ? (dy*HEIGHT/h)*WIDTH+dx*WIDTH/w : 0;
                    if (io_visible!==active || io_address!==addr ||
                        (LATENCY==4 && io_read!==fetch))
                        $fatal(1,"HDMI=%b integer=%b (%0d,%0d): got %b %b %d expected %b %b %d",
                            hdmi,integer_mode,x,y,io_visible,io_read,io_address,active,fetch,addr);
                    n=n+io_visible;
                end
            end
            if (n!=w*h) $fatal(1,"Incorrect visible area");
        end
    endtask

    initial begin
        reset=1;
        tick();
        reset=0;
        scan(0,0);
        scan(0,1);
        scan(1,0);
        scan(1,1);
        $display("PASS %0dx%0d AR %0d/%0d latency %0d LCD and HDMI",WIDTH,HEIGHT,ARX,ARY,LATENCY);
        $finish;
    end
endmodule
