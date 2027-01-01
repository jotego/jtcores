// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise both graphics banks through the real CPS2 download map. A 4 MiB
// program, 256 KiB sound program and 8 MiB samples precede 32 MiB of GFX.
localparam ROM = 32'h10000000, GFX = ROM + 32'hc40040;
integer refreshes = 0, modes = 0, writes = 0, ram_bytes = 0;
always @(posedge dut.sdram_clock) if (!reset) begin
    if (dut.sdram_cke !== 2'b11) $fatal(1,"Both chips must be enabled");
    case ({ras,cas,we})
        3'b000: begin
            if (cs !== (modes==0 ? 2'b10 : 2'b01) || a !== 13'h222)
                $fatal(1,"Expected CL2 BL4 on chip %0d, got CS=%b mode=%h",modes,cs,a);
            modes = modes+1;
        end
        3'b001: begin
            if (cs !== 2'b00) $fatal(1,"Refresh must reach both chips");
            refreshes = refreshes+1;
        end
        3'b010: begin
            if (a[10] && cs !== 2'b00) $fatal(1,"Precharge all must reach both chips");
            if (!a[10] && cs !== 2'b01 && cs !== 2'b10) $fatal(1,"Precharge must select one chip");
        end
        3'b011, 3'b100, 3'b101: begin
            if (cs !== 2'b01 && cs !== 2'b10) $fatal(1,"Expected a single chip");
            if ({ras,cas,we} == 3'b100) writes = writes+1;
        end
    endcase
end

always @(negedge clk) if (dut.ioctl_ram && dut.ioctl_wr) begin
    if (dut.ioctl_addr !== ram_bytes) $fatal(1,"EEPROM offset %h",dut.ioctl_addr);
    ram_bytes = ram_bytes+1;
end

reg [21:0] obj0_addr, obj1_addr;
reg obj_cs = 0;
task automatic read_objects(input bit upper0, upper1, input [20:0] offset,
                            input [31:0] expected0, expected1);
    @(negedge clk);
    obj0_addr = {upper0,offset};
    obj1_addr = {upper1,offset};
    obj_cs = 1;
    fork
        begin
            do @(negedge clk); while (dut.u_game.obj0_ok !== 1);
            if (dut.u_game.obj0_data !== expected0)
                $fatal(1,"Bank 2 address %h got %h expected %h",obj0_addr,dut.u_game.obj0_data,expected0);
        end
        begin
            do @(negedge clk); while (dut.u_game.obj1_ok !== 1);
            if (dut.u_game.obj1_data !== expected1)
                $fatal(1,"Bank 3 address %h got %h expected %h",obj1_addr,dut.u_game.obj1_data,expected1);
        end
    join
    obj_cs = 0;
    repeat (8) @(negedge clk);
endtask

initial begin
    // Isolate the memory clients from the CPU and renderer.
    force dut.u_game.ram_cs = 0;
    force dut.u_game.vram_cs = 0;
    force dut.u_game.oram_cs = 0;
    force dut.u_game.main_cs = 0;
    force dut.u_game.snd_cs = 0;
    force dut.u_game.qsnd_cs = 0;
    force dut.u_game.scr_cs = 0;
    force dut.u_game.obj0_cs = obj_cs;
    force dut.u_game.obj1_cs = obj_cs;
    force dut.u_game.obj0_addr = obj0_addr;
    force dut.u_game.obj1_addr = obj1_addr;
    repeat (10) @(negedge clk);
    reset = 0;
    wait(!dut.init);
    if (modes != 2 || refreshes < 8) $fatal(1,"SDRAM initialization");
    access_mem(1,CMD+4,0);
    command('h300,0);
    // Header entries are little-endian starts in KiB, excluding the header.
    access_mem(1,ROM,  32'h11001000);
    access_mem(1,ROM+4,32'hb1003100);
    access_mem(1,ROM+8,32'hffffb108);
    access_mem(1,GFX,             32'h12345678);
    access_mem(1,GFX+32'h0800000,32'h23456789);
    access_mem(1,GFX+32'h1000000,32'h3456789a);
    access_mem(1,GFX+32'h1800000,32'h456789ab);
    access_mem(1,GFX+8,          32'h56789abc);
    access_mem(1,GFX+32'h0800008,32'h6789abcd);
    access_mem(1,GFX+32'h1000400,32'h789abcde);
    access_mem(1,GFX+32'h1800400,32'h89abcdef);
    command('h301,0);
    if (writes != 32) $fatal(1,"Expected 32 graphics writes, saw %d",writes);
    if (chip[1].dram.Bank0[0] !== 16'h5678 || chip[1].dram.Bank2[0] !== 16'h6789 ||
        chip[1].dram.Bank0['h200000] !== 16'h789a || chip[1].dram.Bank2['h200000] !== 16'h89ab ||
        chip[1].dram.Bank1['h200000] !== 16'hbcde || chip[1].dram.Bank3['h200000] !== 16'hcdef)
        $fatal(1,"Graphics bank or chip alias");
    access_mem(1,CMD+4,1);
    command('h300,0);
    access_mem(1,32'h16000000,32'h01234567);
    command('h301,0);
    if (ram_bytes != 4) $fatal(1,"EEPROM write missing");
    command('h102,0);
    command('h100,0);
    wait(!dut.game_rst);
    // Both readers request simultaneously, then swap between the lower and upper 8 MiB.
    read_objects(0,1,0,32'h12345678,32'h456789ab);
    read_objects(1,0,0,32'h3456789a,32'h23456789);
    read_objects(0,0,2,32'h56789abc,32'h6789abcd);
    @(refreshes);
    read_objects(1,1,256,32'h789abcde,32'h89abcdef);
    $display("PASS Game Bub CPS2 dual SDRAM, graphics interleave and EEPROM");
    $finish;
end
