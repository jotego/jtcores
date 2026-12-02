-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 2-12-2026

if _G.jtnnjema_capture then return end
_G.jtnnjema_capture=true
io.stdout:setvbuf("no")

local machine=manager.machine
local setname=machine.system.name
local m4=setname=="ninjemak" or setname=="youma" or setname=="youma2"
assert(m4 or setname=="galivan" or setname=="galivan2" or setname=="galivan3"
       or setname=="dangar" or setname=="dangara","Unexpected game "..setname)
local screen=assert(machine.screens[":screen"])
local vram=assert(machine.memory.shares[":videoram"])
assert(vram.size==0x800 and vram.bitwidth==8,"Unexpected text RAM layout")
local sprite_device=assert(machine.devices[":spriteram"])
local sprites=emu.item(assert(sprite_device.items["0/m_buffered"]))
assert(sprites.count==(m4 and 0x200 or 0x100) and sprites.size==1,"Unexpected sprite RAM layout")
local root=machine.devices[":"]
local function saved(name)
    local idx=root and root.items["0/"..name]
    return idx and emu.item(idx) or nil
end
local scroll_x,scroll_y=saved("m_scrollx"),saved("m_scrolly")
local screen_flip=saved("m_flip_screen_x")
local display_disable=saved("m_dispdisable")
local tap
local io_state={0,0,0,0,0}
if m4 then
    assert(scroll_x and scroll_x.size==2 and scroll_y and scroll_y.size==2 and display_disable,
        "Expected Ninja Emaki scroll and display registers")
else
    local iosp=assert(machine.devices[":maincpu"].spaces.io)
    tap=iosp:install_write_tap(0x40,0x44,"nnjema_scene_state",
        function(address,value) io_state[address-0x40+1]=value&0xff end)
end
local path=os.getenv("SCENEDUMP_ROOT") or debug.getinfo(1,"S").source:sub(2):match("^(.*)/") or "."
local requested=os.getenv("SCENEDUMP_FRAMES")
local replace=os.getenv("SCENEDUMP_REPLACE")=="1"
local requests,pending={},0
if requested then
    for number in requested:gmatch("%d+") do
        local frame=tonumber(number)
        if not requests[frame] then requests[frame]=true; pending=pending+1 end
    end
    assert(pending>0,"No capture frames")
end
local function quote(value) return "'"..value:gsub("'","'\\''").."'" end
local function command(value) assert(os.execute(value),value) end
local function exists(value)
    local ok=os.execute("test -e "..quote(value))
    return ok==true or ok==0
end
local function write_file(name,value)
    local file=assert(io.open(name,"wb"))
    assert(file:write(value))
    assert(file:close())
end
local busy,serial=false,0
local function capture(frame)
    if busy then return end
    local destination=path.."/scenes/"..frame
    if exists(destination) and not replace then print("PRESERVED "..destination); return end
    busy=true
    serial=serial+1
    local staging=path.."/scratch/capture-"..frame.."-"..os.time().."-"..serial
    local was_paused=machine.paused
    local checkpoint=machine:buffer_save()
    emu.pause()
    local ok,message=xpcall(function()
        command("mkdir -p "..quote(staging).." "..quote(path.."/scenes"))
        local bytes={}
        for address=0,0x7ff do
            bytes[#bytes+1]=string.char(vram:read_u8(address))
        end
        for address=0,sprites.count-1 do
            bytes[#bytes+1]=string.char(sprites:read(address))
        end
        for address=sprites.count,0x1ff do bytes[#bytes+1]="\0" end
        write_file(staging.."/dump.bin",table.concat(bytes))
        local flip=screen_flip and (screen_flip:read(0)~=0 and 1 or 0) or ((io_state[1]>>2)&1)
        local xlo,xhi,ylo,yhi,disable
        if m4 then
            local x,y=scroll_x:read(0),scroll_y:read(0)
            xlo,xhi,ylo,yhi=x&0xff,(x>>8)&0xff,y&0xff,(y>>8)&0xff
            disable=display_disable:read(0)~=0 and 2 or 0
        else
            assert(tap,"Missing Galivan video I/O tap")
            xlo,xhi,ylo,yhi=table.unpack(io_state,2,5)
            if scroll_x and scroll_x.count==2 and scroll_y and scroll_y.count==2 then
                xlo,xhi,ylo,yhi=scroll_x:read(0),scroll_x:read(1),scroll_y:read(0),scroll_y:read(1)
            end
            disable=0
        end
        write_file(staging.."/mmr.bin",string.char(xlo,xhi,ylo,yhi,disable|flip,0,0,0))
        screen:snapshot(staging.."/screen.png")
        assert(exists(staging.."/screen.png"),"Missing native screenshot")
        local previous=staging.."-previous"
        if exists(destination) then assert(os.rename(destination,previous)) end
        local published,err=os.rename(staging,destination)
        if not published then
            if exists(previous) then os.rename(previous,destination) end
            error(err)
        end
        if exists(previous) then command("rm -rf "..quote(previous)) end
        print("CAPTURED "..setname.." "..frame)
    end,debug.traceback)
    local restored,restore_error=pcall(function() assert(machine:buffer_load(checkpoint)) end)
    busy=false
    if not restored then emu.pause(); error("Capture rollback failed: "..tostring(restore_error)) end
    if not was_paused then emu.unpause() end
    if not ok then emu.pause(); error(message) end
end
local key=machine.input:code_from_token("KEYCODE_BACKSLASH")
local last_key,manual_pending=false,false
emu.register_periodic(function()
    if requested then return end
    local pressed=machine.input:code_pressed(key)
    if pressed and not last_key and not busy then manual_pending=true end
    last_key=pressed
    if manual_pending and machine.paused then
        manual_pending=false
        capture(screen:frame_number())
    end
end)
emu.register_frame_done(function()
    if busy then return end
    local frame=screen:frame_number()
    if requested and requests[frame] then
        local ok,message=pcall(capture,frame)
        if not ok then print("CAPTURE ERROR "..tostring(message)); machine:exit(); return end
        requests[frame]=nil
        pending=pending-1
        if pending==0 then
            local done=os.getenv("SCENEDUMP_DONE")
            if done then write_file(done,"complete\n") end
            machine:exit()
        end
    elseif manual_pending then
        manual_pending=false
        local ok,message=pcall(capture,frame)
        if not ok then print("CAPTURE ERROR "..tostring(message)); emu.pause() end
    end
end)
