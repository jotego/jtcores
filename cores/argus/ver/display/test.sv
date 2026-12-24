/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, pxl_cen=0;
reg reg_cs=0, cpu_wr_n=1, busak_n=1, ram_we=0;
reg [3:0] reg_addr=0;
reg [7:0] cpu_dout=0;
reg [12:0] ram_addr;
reg [7:0] ram_data;
wire [7:0] debug_bus=8'd2;
wire [3:0] ioctl_addr=4'd10;
wire [7:0] st_dout, ioctl_din, dma_data;
wire [12:0] dma_addr;
wire [12:0] work_addr=busak_n ? ram_addr : dma_addr;
wire flip, busrq_n;
reg [15:0] map_x=16'hff92;
reg [8:0] map_y=117, scr_x=37, scr_y=248;
reg [15:0] charam_data, tile_data, color_data, shade_data;
reg [7:0] image [0:65535];
wire HS, VS, LHBL, LVBL, ym_cen, fix_cs, scr_cs, back_cs, obj_cs, idx_cs, desc_cs;
wire [8:0] cpu_v;
wire [9:0] charam_addr, tile_addr, color_addr;
wire [6:0] shade_addr;
wire [13:2] fix_addr;
wire [14:2] scr_addr;
wire [16:2] back_addr, obj_addr;
wire [14:1] idx_addr, desc_addr;
wire [3:0] red, green, blue;
wire [1:0] late;
wire [8:0] pcb_h, pcb_v;
wire pcb_hs_n, pcb_sync_n, pcb_active;
integer transfers, checked=0, opaque=0, mixed=0;

function automatic [15:0] cell_data(input integer a);
    return 16'h2147 ^ (a*1337) ^ (a>>5);
endfunction

function automatic [31:0] gfx(input integer a);
    return (a*32'hbc1735ef)^32'h87654321;
endfunction

function automatic [7:0] pattern(input integer code, u, v, size, pal);
    reg [31:0] word_data;
    begin
        word_data=gfx(code*size*(size/8)+u/8*size+v);
        return {pal[3:0],word_data[4*((u%8)^1)+:4]};
    end
endfunction

function automatic [7:0] lookup(input integer layer,x,y);
    integer size, code, u, v;
    reg [15:0] attr, idx;
    begin
        size=layer==0 ? 8 : 16;
        if (layer==2) begin
            idx=cell_data((x/16)*4+y/128);
            if (idx[15]) y=y^127;
            if (idx[14]) x=x^15;
            attr=cell_data(idx[10:0]*8+(y/16)%8);
            code={attr[15:14],attr[7:0]};
        end else begin
            attr=cell_data(32*(x/size)+y/size);
            code=attr[7:0]+((layer==0 && attr[14]) ? 256 : 0);
        end
        u=x%size;
        v=y%size;
        return pattern(code,attr[12] ? size-1-u : u,attr[13] ? size-1-v : v,size,attr[11:8]);
    end
endfunction

wire [15:0] idx_data=cell_data(idx_addr), desc_data=cell_data(desc_addr);
wire [31:0] obj_data=gfx(obj_addr);
wire [14:0] pattern_addr[0:2];
wire [2:0] pattern_cs={back_cs,scr_cs,fix_cs};
wire [2:0] ready;
assign pattern_addr[0]={3'd0,fix_addr};
assign pattern_addr[1]={2'd0,scr_addr};
assign pattern_addr[2]=back_addr;

for (genvar n=0;n<3;n++) begin : rom
    reg [14:0] last;
    reg [5:0] delay;
    always @(posedge clk) begin
        last<=pattern_addr[n];
        if (!pattern_cs[n] || last!=pattern_addr[n]) delay<=12+20*n;
        else if (delay!=0) delay<=delay-1'd1;
    end
    assign ready[n]=pattern_cs[n] && last==pattern_addr[n] && delay==0;
end

wire fix_ok=ready[0], scr_ok=ready[1], back_ok=ready[2];
wire [31:0] fix_data=fix_ok ? gfx(fix_addr) : 'x;
wire [31:0] scr_data=scr_ok ? gfx(scr_addr) : 'x;
wire [31:0] back_data=back_ok ? gfx(back_addr) : 'x;
reg [4:0] age=0;
reg starve=0, slow_rom=0;
wire idx_ok=age==8, desc_ok=age==20, obj_ok=!starve && (slow_rom ? age[2:0]==4 : age[1:0]==0);
reg [3:0] gfx_en=15;

jtargus_video uut(.*);

jtargus_timer u_pcb(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .h          ( pcb_h      ),
    .v          ( pcb_v      ),
    .h_window_n ( pcb_hs_n   ),
    .csync_n    ( pcb_sync_n ),
    .v_active   ( pcb_active )
);

jtframe_ram #(.AW(13)) u_work(
    .clk  ( clk       ),
    .cen  ( 1'b1      ),
    .addr ( work_addr ),
    .we   ( ram_we    ),
    .data ( ram_data  ),
    .q    ( dma_data  )
);

always @(posedge clk) begin
    busak_n<=busrq_n;
    if (uut.list_we) begin
        if (uut.u_obj.slot!==uut.u_obj.IDLE || uut.u_obj.busy!==0)
            $fatal(1,"FAIL sprite scan during DMA at %d,%d",uut.hdump,uut.vdump);
        if (busak_n || dma_addr!==(13'h120b+16*(transfers/5)+transfers%5))
            $fatal(1,"FAIL DMA transfer %d at %h",transfers,dma_addr);
        transfers++;
    end
    charam_data<=cell_data(charam_addr);
    tile_data<=cell_data(tile_addr);
    color_data<=cell_data(color_addr);
    shade_data<=cell_data(shade_addr);
    age<=age+1'd1;
end

task automatic tick;
    #2 clk=1;
    #2 clk=0;
endtask

task automatic write_mmr(input [3:0] addr, input [7:0] data);
    reg_cs=1;
    cpu_wr_n=0;
    reg_addr=addr;
    cpu_dout=data;
    tick();
    reg_cs=0;
    cpu_wr_n=1;
endtask

task automatic scroll_x;
    write_mmr(0,map_x[7:0]);
    write_mmr(1,map_x[15:8]);
    write_mmr(8,scr_x[7:0]);
    write_mmr(9,scr_x[8]);
endtask

task automatic sprite(input integer n, left, top, flags);
    integer x,y,code;
    reg [7:0] p;
    begin
        ram_we=1;
        ram_addr=13'h120b+16*n;
        ram_data=top;
        tick();
        ram_addr++;
        ram_data=left;
        tick();
        ram_addr++;
        ram_data=flags|(left<0);
        tick();
        ram_addr++;
        ram_data=n+5;
        tick();
        ram_addr++;
        ram_data=n;
        tick();
        ram_we=0;
        if (flags&2) begin
            code=(flags>>6)*256+n+5;
            for (integer v=0;v<16;v++) for (integer u=0;u<16;u++) begin
                x=left+u;
                y=(top+v)&255;
                p=pattern(code,flags&16 ? 15-u : u,flags&32 ? 15-v : v,16,n);
                if (x>=0 && x<256 && p[3:0]!=15) image[y*256+x]=p;
            end
        end
    end
endtask

function automatic [11:0] mix(input [7:0] tx, fg, bg, obj, input [3:0] mask);
    reg [15:0] color, ink;
    reg show_tx,show_fg,show_obj,show_bg;
    integer a,b,total;
    begin
        show_tx=mask[0] && tx[3:0]!=15;
        show_fg=mask[2] && fg[3:0]!=15 && !show_tx;
        show_obj=mask[3] && !show_tx && !(show_fg && obj[7]);
        ink=cell_data(obj&127);
        show_bg=(show_tx || show_fg || mask[1]) && (!show_obj || obj[3:0]==15 || ink[11]);
        color=cell_data(show_tx ? 768+tx : show_fg ? 256+fg : bg);
        a=show_bg ? {color[7:0],color[15:12]} : 0;
        b=show_obj ? {ink[7:0],ink[15:12]} : 0;
        for (integer lane=0;lane<3;lane++) begin
            total=(a&15)+(ink[8+lane] ? -(b&15) : (b&15));
            mix[4*lane+:4]=total<0 ? 0 : total>15 ? 31-total : total;
            a=a>>4;
            b=b>>4;
        end
    end
endfunction

task automatic prepare_list;
    begin
        uut.u_timer.H=244;
        uut.u_timer.vdump=495;
        uut.u_timer.vrender=496;
        uut.u_timer.vrender1=497;
        transfers=0;
        for (integer n=0;n<65536;n++) image[n]=255;
    end
endtask

task automatic copy_list;
    begin
        if (busrq_n!==1) $fatal(1,"FAIL early bus request");
        repeat (3*384) begin
            pxl_cen=0;
            repeat (7) tick();
            if (uut.hdump==245 && uut.vdump==495 && busrq_n!==0)
                $fatal(1,"FAIL missing bus request at V496");
            pxl_cen=1;
            tick();
        end
        if (transfers!=480 || busrq_n!==1) $fatal(1,"FAIL DMA count %d",transfers);
        pxl_cen=0;
        transfers=0;
    end
endtask

task automatic last_line(input bit reverse, slow);
    integer draws,pixels;
    begin
        slow_rom=slow;
        prepare_list();
        write_mmr(15,{reverse,7'd0});
        for (integer n=0;n<96;n++)
            sprite(n,(n%24)*11-10,reverse ? 1 : 239,2+16*(n%16));
        copy_list();
        uut.u_timer.H=255;
        uut.u_timer.vdump=491;
        uut.u_timer.vrender=492;
        uut.u_timer.vrender1=493;
        draws=0;
        pixels=0;
        repeat (7*384) begin
            for (integer i=0;i<8;i++) begin
                pxl_cen=i==7;
                if (uut.u_obj.draw) draws++;
                if (pxl_cen && uut.vdump==495 && uut.hdump<256) begin
                    if (late[1]!==slow)
                        $fatal(1,"FAIL last sprite line deadline flip %b",reverse);
                    if (!slow && uut.obj_pxl!==image[reverse ? 16*256+255-uut.hdump : 239*256+uut.hdump])
                        $fatal(1,"FAIL last sprite line at %d",uut.hdump);
                    pixels++;
                end
                tick();
            end
        end
        pxl_cen=0;
        if (draws!=96 || pixels!=256 || transfers!=480 || busrq_n!==1)
            $fatal(1,"FAIL last line draws %d pixels %d DMA %d",draws,pixels,transfers);
    end
endtask

task automatic scan(input bit reverse);
    integer x,y,h,v;
    reg [7:0] a,b,c,d;
    reg [8:0] sampled_y;
    reg [11:0] expected, previous;
    reg active;
    reg [1:0] visible;
    begin
        slow_rom=!reverse;
        prepare_list();
        scroll_x();
        write_mmr(2,map_y[7:0]);
        write_mmr(3,map_y[8]);
        write_mmr(10,scr_y[7:0]);
        write_mmr(11,scr_y[8]);
        write_mmr(12,1);
        write_mmr(15,{reverse,7'd0});
        if (flip!==reverse || st_dout!==map_y[7:0] || ioctl_din!==scr_y[7:0])
            $fatal(1,"FAIL video MMR flip, status or dump");
        visible=0;
        previous=0;
        for (integer n=0;n<96;n++)
            sprite(n,(n%24)*11-10,flip ? 224 : 16,flip || n<24 ? 2+16*(n%16) : 0);
        copy_list();
        uut.u_timer.H=255;
        uut.u_timer.LVBL=0;
        uut.u_timer.LVBL1=0;
        uut.u_timer.LVBL2=0;
        uut.u_timer.vdump=267;
        uut.u_timer.vrender=268;
        uut.u_timer.vrender1=269;
        repeat (20*384+3) begin
            pxl_cen=0;
            h=uut.hdump;
            v=uut.vdump;
            if (h==256) begin
                map_x+=3;
                scr_x+=7;
                scroll_x();
            end else repeat (4) tick();
            if ((v[1:0]==0 && h==320) || (v[1:0]==2 && h==340)) begin
                scr_y+=9'd37;
                write_mmr(10,scr_y[7:0]);
                write_mmr(11,scr_y[8]);
                tick();
            end else repeat (3) tick();
            pxl_cen=1;
            if (HS) sampled_y=scr_y;
            if (h==320) starve=!flip && v==272;
            active=h<256 && v>=272;
            if (h==295) gfx_en=flip ? v[3:0] : 15;
            #1;
            if (v>=272 && {LHBL,LVBL}!=={h>=2 && h<258, v!=272 || (h!=256 && h!=257)})
                $fatal(1,"FAIL external blanking H%d V%d %b%b",h,v,LHBL,LVBL);
            if (visible[1]) begin
                if (!gfx_en && {red,green,blue}!==0) $fatal(1,"FAIL hidden layers %h",{red,green,blue});
                if ({red,green,blue}!==previous) $fatal(1,"FAIL DAC %d,%d %h/%h",h,v,{red,green,blue},previous);
                mixed++;
            end else if (v>=272 && {red,green,blue}!==0) $fatal(1,"FAIL RGB during blank");
            visible={visible[0],active};
            previous=expected;
            if (active) begin
                x=flip ? 255-h : h;
                y=flip ? 511-v : v-256;
                a=lookup(0,x,y);
                b=lookup(1,(x+scr_x)&511,(y+sampled_y)&511);
                c=lookup(2,(x+map_x)&65535,(y+map_y)&511);
                d=!flip && v==273 ? 8'hff : image[y*256+x];
                expected=mix(a,b,c,d,gfx_en);
                if ({uut.fix_pxl,uut.scr_pxl,uut.back_pxl,uut.obj_pxl}!=={a,b,c,d})
                    $fatal(1,"FAIL %d,%d flip %b fix %h/%h scr %h/%h map %h/%h obj %h/%h",h,v,flip,uut.fix_pxl,a,uut.scr_pxl,b,uut.back_pxl,c,uut.obj_pxl,d);
                if (late!=={!flip && v==273,1'b0} || !uut.lhbl || !uut.lvbl) $fatal(1,"FAIL blank/late %d,%d %b",h,v,late);
                checked++;
                if (d!=255) opaque++;
            end
            tick();
        end
        pxl_cen=0;
    end
endtask

task automatic check_raster;
    reg active;
    begin
        rst=1;
        tick();
        uut.u_timer.H=246;
        uut.u_timer.vdump=511;
        uut.u_timer.vrender=220;
        uut.u_timer.vrender1=221;
        rst=0;
        pxl_cen=1;
        transfers=0;
        repeat (384*292) tick();
        transfers=0;
        active=0;
        repeat (384*292) begin
            if (pcb_h==140) active=pcb_active;
            if (LHBL!==(pcb_h>=268 || pcb_h<140) || LVBL!==active)
                $fatal(1,"FAIL blanking at PCB H%d V%d",pcb_h,pcb_v);
            if (HS!==!pcb_hs_n || !(HS || VS)!==pcb_sync_n || VS!==(pcb_v>=224 && pcb_v<232))
                $fatal(1,"FAIL sync at PCB H%d V%d HS=%b VS=%b CSYNCn=%b",pcb_h,pcb_v,HS,VS,pcb_sync_n);
            tick();
        end
        pxl_cen=0;
    end
endtask

initial begin
    repeat(5) tick();
    uut.u_timer.H=244;
    rst=0;
    tick();
    if (flip!==1 || st_dout!==8'h5a || ioctl_din!==8'ha5)
        $fatal(1,"FAIL video MMR restore");
    scan(0);
    scan(1);
    last_line(0,0);
    last_line(1,0);
    last_line(0,1);
    check_raster();
    if (checked!=8192 || mixed!=checked || opaque<6000) $fatal(1,"FAIL coverage %d %d",checked,opaque);
    $display("PASS Argus JTFRAME %d pixels %d opaque",checked,opaque);
    $finish;
end

endmodule
