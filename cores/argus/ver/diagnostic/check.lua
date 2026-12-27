local cpu = manager.machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local audio = manager.machine.devices[":audiocpu"].spaces["program"]
local screen = manager.machine.screens[":screen"]
local count, reads, events = 0, 0, ""
local fault = os.getenv("ARGUS_FAULT") or ""
local taps = {}
taps[1] = space:install_read_tap(0x7f00, 0x7fff, "markers", function(addr, data, mask)
    events = events .. string.format("%02x",addr & 255)
end)
taps[2] = audio:install_read_tap(0xc000,0xc000,"latch",function()
    reads = reads + 1
end)
local loc = tonumber(os.getenv("ARGUS_FAULT_ADDR"))
if loc then
    local bus = fault == "audio" and audio or space
    taps[3] = bus:install_read_tap(loc, loc, "bit", function(addr, data, mask)
        return data ~ (fault == "high" and 0x80 or 8)
    end)
end
local command = 0
local sound = ""
taps[4] = space:install_read_tap(0x7c08, 0x7c0c, "pending", function()
    return command > 0 and 1 or 0
end)
taps[5] = space:install_read_tap(0x7e00, 0x7e00, "command", function()
    local c = command
    command = 0
    return c
end)
taps[6] = audio:install_read_tap(0x3f00, 0x3fff, "sound", function(addr, data, mask)
    sound = sound .. string.format("%02x",addr & 255)
end)
local seen = {}
emu.register_frame_done(function()
    assert(taps[1] and taps[2])
    count = count + 1
    if fault == "command" and count == 275 then command = 54 end
    if #sound > 0 then print("SOUND", sound) sound = "" end
    if count % 60 == 0 then
        print("FRAME", count, cpu.state["PC"].value, reads)
        reads = 0
    end
    if #events > 0 then
        print("TX", events)
        events = ""
    end
    local page = space:read_u8(0xe015)
    if count > 100 and space:read_u8(0xe027)==0 and space:read_u8(0xe003)==3 and not seen[page] then
        seen[page]=true
        screen:snapshot("page"..page..".png")
    end
    if count == 410 then screen:snapshot("result.png") end
    if count >= (fault == "" and 2000 or 430) then manager.machine:exit() end
end,"diagnostic")
