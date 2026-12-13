-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 12-12-2026

assert(not mamedump, "mamedump.lua is already loaded")
assert(emu.app_version() == "0.282", "Use MAME 0.282 for this capture binding")
local lfs = require("lfs")
local machine = manager.machine
assert(machine.system.name == "topspeed", "This capture binding requires topspeed")
local screen = assert(machine.screens[":screen"])
local main = assert(machine.devices[":maincpu"]).spaces.program
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local base = source:match("^(.*)/") or "."
local output = os.getenv("TOPSPE_DUMP_OUTPUT") or base.."/scenes"
local work = os.getenv("TOPSPE_DUMP_WORK") or base.."/scratch/mamedump"
local target = tonumber(os.getenv("TOPSPE_DUMP_FRAME") or "")
local replace = os.getenv("TOPSPE_DUMP_REPLACE") == "1"
local key = machine.input:seq_from_tokens("KEYCODE_BACKSLASH")
local pending, key_down, requested, failed
local ram_layout = {
    { address=0x800000, size=0x10000, offset=0x00000, restore="workram.bin", raster=true },
    { address=0x500000, size=0x04000, offset=0x10000, restore="palram.bin" },
    { address=0xa00000, size=0x10000, offset=0x14000, restore="tile0ram.bin" },
    { address=0xb00000, size=0x10000, offset=0x24000, restore="tile1ram.bin" },
    { address=0xd00000, size=0x01000, offset=0x34000, restore="spriteram.bin" },
    { address=0xe00000, size=0x10000, offset=0x35000, restore="spritemap.bin" },
}
local mmr_layout = {
    { device=":pc080sn_1", base=0xa00000, size=16, seek=0 },
    { device=":pc080sn_2", base=0xb00000, size=16, seek=16 },
}
local definitions = {
    { "cfg/mem.yaml", "560385289 2464" },
    { "cfg/mmr.yaml", "354453940 641" },
    { "ver/game/rest2bin.sh", "2183163912 755" },
}
local function quote(path) return "'"..path:gsub("'", "'\\''").."'" end
for _, entry in ipairs(definitions) do
    local path = base.."/../../"..entry[1]
    local pipe = assert(io.popen("cksum < "..quote(path), "r"))
    local checksum = pipe:read("*a"):match("^(%d+%s+%d+)")
    pipe:close()
    assert(checksum == entry[2], "Capture layout changed: "..path)
end
for _, block in ipairs(mmr_layout) do
    local device = assert(machine.devices[block.device], "Missing "..block.device)
    local item = assert(device.items["0/m_ctrl"], "Missing "..block.device.." m_ctrl")
    block.item = emu.item(item)
    assert(block.item.count * 2 == block.size, "Wrong register count for "..block.device)
end

local function mkdir(path)
    local current = path:sub(1,1) == "/" and "/" or ""
    for part in path:gmatch("[^/]+") do
        current = current..part.."/"
        if not lfs.attributes(current) then assert(lfs.mkdir(current)) end
        assert(lfs.attributes(current, "mode") == "directory", "Not a directory: "..current)
    end
end

mkdir(output)
mkdir(work)
assert(lfs.attributes(output, "dev") == lfs.attributes(work, "dev"),
    "Scene folder and staging folder must be on the same filesystem")

local function write(path, data, mode)
    local file = assert(io.open(path, mode or "wb"))
    assert(file:write(data))
    assert(file:close())
end

local function log(message)
    print(message)
    write(work.."/capture.log", message.."\n", "a")
end

local function free_path(frame, kind)
    local serial = 0
    while true do
        local path = work.."/"..frame.."."..kind.."-"..serial
        if not lfs.attributes(path) then return path end
        serial = serial + 1
    end
end

local function read_ram()
    local blocks, offset = {}, 0
    for _, block in ipairs(ram_layout) do
        assert(offset == block.offset, "Incorrect RAM offset for "..block.restore)
        local data = {}
        local addr = block.address
        if block.raster then
            for i = 0, 0x1fe, 2 do
                data[#data+1] = string.pack("<I2I2", main:read_u16(addr+i), main:read_u16(addr+0x200+i))
            end
            addr = addr + 0x400
        end
        for address = addr, block.address+block.size-2, 2 do
            data[#data+1] = string.pack("<I2", main:read_u16(address))
        end
        blocks[#blocks+1] = table.concat(data)
        assert(#blocks[#blocks] == block.size, "Incorrect RAM length for "..block.restore)
        offset = offset + block.size
    end
    return table.concat(blocks)
end

local function read_mmr()
    local blocks, offset = {}, 0
    for _, block in ipairs(mmr_layout) do
        assert(offset == block.seek, "Incorrect MMR seek for "..block.device)
        local data = {}
        for i = 0, block.size//2-1 do data[#data+1] = string.pack("<I2", block.item:read(i)) end
        blocks[#blocks+1] = table.concat(data)
        offset = offset + block.size
    end
    return table.concat(blocks)
end

local function freeze(p)
    for _, block in ipairs(ram_layout) do
        p.taps[#p.taps+1] = main:install_write_tap(block.address, block.address+block.size-1,
            "topspe_hold_"..block.restore, function(address) return main:read_u16(address) end)
    end
    for _, block in ipairs(mmr_layout) do
        for _, range in ipairs({{0x40000,0},{0x20000,2},{0x50000,4}}) do
            local address, first = block.base+range[1], range[2]
            p.taps[#p.taps+1] = main:install_write_tap(address, address+3, "topspe_hold_mmr",
                function(a) return block.item:read(first+(a-address)//2) end)
        end
    end
end

local function unfreeze(p)
    for _, tap in ipairs(p.taps) do tap:remove() end
    p.taps = {}
end

local function restore(p)
    unfreeze(p)
    assert(machine:buffer_load(p.checkpoint), "MAME could not restore the machine")
    if p.paused then emu.pause() end
    assert(screen:frame_number() == p.frame, "Machine frame did not restore")
    assert(read_ram() == p.ram and read_mmr() == p.mmr, "Restored video state differs")
    p.restored = true
end

local function publish(p)
    local backup
    if lfs.attributes(p.destination) then
        assert(replace, "Scene already exists: "..p.destination)
        backup = free_path(p.frame, "previous")
        assert(os.rename(p.destination, backup))
    end
    local ok, err = os.rename(p.stage, p.destination)
    if not ok and backup then assert(os.rename(backup, p.destination)) end
    assert(ok, err)
end

local function begin_capture()
    assert(not pending and not failed, "Capture unavailable")
    local frame = screen:frame_number()
    local destination = output.."/"..frame
    assert(replace or not lfs.attributes(destination), "Scene already exists: "..destination)
    local p = {frame=frame, destination=destination, paused=machine.paused, taps={}}
    if not target then
        p.checkpoint = machine:buffer_save()
        assert(p.checkpoint and #p.checkpoint > 0, "MAME could not checkpoint the machine")
    end
    p.ram, p.mmr = read_ram(), read_mmr()
    assert(#p.ram == 282624 and #p.mmr == 32, "Invalid Top Speed capture sizes")
    p.stage = free_path(frame, "pending")
    assert(lfs.mkdir(p.stage))
    pending = p
    write(p.stage.."/dump.bin", p.ram..p.mmr)
    write(p.stage.."/mmr.bin", p.mmr)
    p.mode = main:read_u16(0x400010)
    freeze(p)
    requested = false
    if p.paused then emu.unpause() end
end

local function finish_capture(p)
    local frame = screen:frame_number()
    if frame == p.frame then return end
    assert(frame == p.frame+1, "Missed held reference frame")
    assert(read_ram() == p.ram and read_mmr() == p.mmr, "Held video state changed")
    local path = p.stage.."/screen.png"
    assert(not screen:snapshot(path), "MAME snapshot failed")
    local png = assert(io.open(path, "rb"))
    local header = png:read(24)
    assert(png:close())
    assert(header and header:sub(1,8) == "\137PNG\r\n\26\n", "Invalid PNG signature")
    local width, height = string.unpack(">I4I4", header, 17)
    assert(width == 320 and height == 240, "Unexpected native snapshot dimensions")
    if target then unfreeze(p) else restore(p) end
    publish(p)
    pending = nil
    mamedump.last_frame = p.frame
    log(string.format("MAMEDUMP_OK frame=%d reference=%d mode=%04x resumed=%s paused=%s",
        p.frame, frame, p.mode, tostring(not target), tostring(p.paused)))
    if target then machine:exit() else machine:popmessage("Saved scene "..p.frame) end
end

local function fail(message)
    local p = pending
    if p then
        local ok, err = pcall(function()
            if p.checkpoint and not p.restored then restore(p) else unfreeze(p) end
        end)
        if not ok then
            failed = true
            emu.pause()
            message = tostring(message).."; rollback failed: "..tostring(err)
        end
    end
    pending, requested = nil, false
    log("MAMEDUMP_ERROR "..tostring(message))
    if target then machine:exit() else machine:popmessage("Capture failed. See "..work.."/capture.log") end
end

local function port_field(tag, mask)
    for _, field in pairs(assert(machine.ioport.ports[tag]).fields) do
        if field.mask == mask then return field end
    end
    error(string.format("Missing %s field %02x", tag, mask))
end

local inputs
if target and os.getenv("TOPSPE_DUMP_AUTOPLAY") ~= "0" then
    local coin, start, gas = port_field(":IN0", 8), port_field(":IN1", 8), port_field(":GAS", 7)
    inputs = {
        [420]=function() coin:set_value(1) end,
        [424]=function() coin:clear_value() end,
        [450]=function() start:set_value(1) end,
        [456]=function() start:clear_value() end,
        [510]=function() gas:set_value(7) end,
    }
end

mamedump = { ram_layout=ram_layout, mmr_layout=mmr_layout }
function mamedump.capture()
    if pending or failed then return end
    local ok, err = pcall(begin_capture)
    if not ok then fail(err) end
end
emu.register_frame_done(function()
    if target or failed then return end
    local pressed = machine.input:seq_pressed(key)
    if pressed and not key_down and not pending then requested = true end
    key_down = pressed
    if requested and machine.paused then mamedump.capture() end
end)
mamedump.frame_notifier = emu.add_machine_frame_notifier(function()
    if failed then return end
    local ok, err = pcall(function()
        if pending then finish_capture(pending); return end
        local frame = screen:frame_number()
        if inputs and inputs[frame] then inputs[frame]() end
        if target and frame >= target then
            assert(frame == target, "Missed requested frame")
            begin_capture()
        elseif requested then
            begin_capture()
        end
    end)
    if not ok then fail(err) end
end)
log("MAMEDUMP_READY game=topspeed mame="..emu.app_version().." mode="..(target and "frame" or "keypress"))
if not target then machine:popmessage("Capture scene: backslash (\\)") end
