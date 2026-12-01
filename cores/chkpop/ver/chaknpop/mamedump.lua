-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 1-12-2026

if _G.jtchkpop_capture then return end
_G.jtchkpop_capture=true
io.stdout:setvbuf("no")

local machine=manager.machine
assert(machine.system.name=="chaknpop", "Expected chaknpop")
local screen=assert(machine.screens[":screen"])
local layout={
    {tag=":tx_ram", size=0x400},
    {tag=":attr_ram", size=0x40},
    {tag=":spr_ram", size=0xc0},
    {tag=":vram", size=0x8000}
}
for _,region in ipairs(layout) do
    region.share=assert(machine.memory.shares[region.tag], "Missing " .. region.tag)
    assert(region.share.size==region.size and region.share.bitwidth==8, "Unexpected layout for " .. region.tag)
end
local cpu=assert(machine.devices[":maincpu"])
local program=assert(cpu.spaces.program)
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
        for _,region in ipairs(layout) do
            for address=0,region.size-1 do
                bytes[#bytes+1]=string.char(region.share:read_u8(address))
            end
        end
        write_file(staging.."/dump.bin",table.concat(bytes))
        write_file(staging.."/mmr.bin",string.char(program:read_u8(0x880c),0,0,0))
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
        print("CAPTURED chaknpop "..frame)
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
