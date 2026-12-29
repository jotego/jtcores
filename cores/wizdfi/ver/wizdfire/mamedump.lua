-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 29-12-2026

assert(emu.app_version() == "0.282", "MAME 0.282 is required")
assert(not mamedump, "mamedump.lua is already loaded")
local lfs = require("lfs")
local machine = manager.machine
assert(machine.system.name == "wizdfire", "Expected wizdfire")
local screen = assert(machine.screens[":screen"])
assert(screen:frame_number() <= 1, "Load mamedump.lua at MAME startup")
local mem = assert(machine.devices[":maincpu"].spaces.program)
local palette = assert(machine.palettes[":palette"])
local function item(tag, name, count)
    local data = emu.item((assert(machine.devices[tag].items["0/"..name], tag.." "..name)))
    assert(data.size == 2 and data.count == count, "Changed "..tag.." "..name)
    return data
end
local priority = item(":deco_common", "m_priority", 1)

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local folder = assert(source:match("^(.*)/[^/]+$"), "Use the full startup script path")
local output = os.getenv("MAMEDUMP_OUTPUT") or folder.."/scenes"
local work = os.getenv("MAMEDUMP_WORK") or folder.."/scratch/mamedump"
local replace = os.getenv("MAMEDUMP_REPLACE") == "1"
local target = tonumber(os.getenv("MAMEDUMP_FRAME"))
local key = machine.input:seq_from_tokens("KEYCODE_BACKSLASH")

local cab = os.getenv("MAMEDUMP_CAB")
if cab then
    local player = machine.ioport.ports[":INPUTS"].fields
    local keys = {
        coin=machine.ioport.ports[":SYSTEM"].fields["Coin 1"],
        ["1p"]=player["1 Player Start"], right=player["P1 Right"], left=player["P1 Left"],
        b1=player["P1 Button 1"], b2=player["P1 Button 2"],
    }
    local events, frame, active = {}, 1
    for line in io.lines(cab) do
        local count, button = line:match("^(%d+)%s*(%w*)%s*$")
        assert(count, "Invalid boot.cab line: "..line)
        if button ~= "" then events[frame] = assert(keys[button], "Unknown input: "..button) end
        frame = frame + tonumber(count)
        events[frame] = false
    end
    emu.register_frame_done(function()
        local next_key = events[screen:frame_number()]
        if next_key == nil then return end
        if active then active:clear_value() end
        active = next_key
        if active then active:set_value(1) end
    end)
end

local blocks = {
    { address=0x380000, size=0x2000, share=":paletteram", active=true },
    { address=0x200000, size=0x1000 },
    { address=0x202000, size=0x1000 },
    { address=0x208000, size=0x1000 },
    { address=0x20a000, size=0x1000 },
    { address=0x20c000, size=0x0800, share=":pf3_rowscroll" },
    { address=0x20e000, size=0x0800, share=":pf4_rowscroll" },
    { address=0x340000, size=0x0800, buffer=item(":spriteram1", "m_buffered", 1024) },
    { address=0x360000, size=0x0800, buffer=item(":spriteram2", "m_buffered", 1024) },
}
for _, block in ipairs(blocks) do
    if block.share then
        block.memory = assert(machine.memory.shares[block.share], block.share)
        assert(block.memory.size == block.size, "Share size changed: "..block.share)
    end
end

local pending, fatal, requested, held
local registers = {
    { base=0x300000, words={0,0,0,0,0,0,0,0} },
    { base=0x310000, words={0,0,0,0,0,0,0,0} },
}
for _, block in ipairs(registers) do
    block.tap = mem:install_write_tap(block.base, block.base+15, "mamedump_ctl_"..block.base,
        function(address, data, mask)
            local index = (address-block.base)//2+1
            local old = block.words[index]
            if pending then return old end
            block.words[index] = (old & ~mask) | (data & mask)
        end)
end

local function mkdir(path)
    if lfs.attributes(path, "mode") == "directory" then return end
    local parent = path:match("^(.*)/[^/]+$")
    if parent and parent ~= "" then mkdir(parent) end
    assert(lfs.mkdir(path))
end

local function write(path, data)
    local file = assert(io.open(path, "wb"))
    assert(file:write(data))
    assert(file:close())
end

local function read_word(block, offset)
    if block.buffer then return block.buffer:read(offset//2) end
    if block.active then
        local rgb = palette:pen_color(offset//4)
        if offset%4 == 0 then return rgb & 255 end
        return (rgb & 0xff00) | ((rgb >> 16) & 255)
    end
    if block.memory then return block.memory:read_u16(offset) end
    return mem:read_u16(block.address+offset)
end

local function dump_video()
    local words = {}
    for _, block in ipairs(blocks) do
        for offset=0,block.size-2,2 do
            words[#words+1] = string.pack(">I2", read_word(block, offset))
        end
    end
    local bytes = table.concat(words)
    assert(#bytes == 32768, "Unexpected video dump size")
    return bytes
end

local function hold_video(scene)
    for _, block in ipairs(blocks) do
        if block.active or block.buffer then
            for offset=0,block.size-2,2 do
                mem:write_u16(block.address+offset,read_word(block,offset))
            end
        end
        scene.taps[#scene.taps+1] = mem:install_write_tap(block.address, block.address+block.size-1,
            "mamedump_ram_"..block.address, function(address) return read_word(block, address-block.address) end)
    end
    scene.taps[#scene.taps+1] = mem:install_write_tap(0x320000, 0x320001, "mamedump_priority",
        function() return scene.priority end)
end

local function release(scene)
    for _, tap in ipairs(scene.taps) do tap:remove() end
    scene.taps = {}
    if scene.state then
        assert(machine:buffer_load(scene.state), "MAME could not restore the machine")
        assert(screen:frame_number() == scene.frame, "MAME frame did not restore")
        assert(dump_video() == scene.dump, "MAME video state did not restore")
    end
    if scene.paused then emu.pause() end
end

local function unique(frame, kind)
    local serial, path = 0
    repeat
        path = string.format("%s/%d.%s-%d", work, frame, kind, serial)
        serial = serial+1
    until not lfs.attributes(path)
    return path
end

local function begin_capture()
    local frame = screen:frame_number()
    local dest = output.."/"..frame
    if lfs.attributes(dest) and not replace then
        if target then error("Scene already exists: "..dest) end
        machine:popmessage("Scene "..frame.." already exists")
        requested = false
        return
    end
    if lfs.attributes(dest) then
        local known = { ["."]=true, [".."]=true, ["dump.bin"]=true, ["mmr.bin"]=true, ["screen.png"]=true }
        for file in lfs.dir(dest) do assert(known[file], "Unexpected file: "..dest.."/"..file) end
    end
    local scene = { frame=frame, dest=dest, taps={}, paused=machine.paused, dump=dump_video() }
    if not target then scene.state = assert(machine:buffer_save(), "MAME checkpoint failed") end
    pending = scene
    scene.path = unique(frame, "pending")
    assert(lfs.mkdir(scene.path))
    write(scene.path.."/dump.bin", scene.dump)
    local mmr = {}
    for _, block in ipairs(registers) do
        mmr[#mmr+1] = string.pack("<I2I2I2I2I2I2I2I2", table.unpack(block.words))
    end
    scene.priority = priority:read(0)
    scene.mmr = table.concat(mmr)..string.pack("<I2", scene.priority)
    hold_video(scene)
    requested = false
    if scene.paused then emu.unpause() end
end

local function finish_capture()
    local scene = pending
    local reference_frame = screen:frame_number()
    assert(reference_frame == scene.frame+1, "Missed held video frame")
    assert(dump_video() == scene.dump and priority:read(0) == scene.priority, "Held video state changed")
    assert(not screen:snapshot(scene.path.."/screen.png"), "MAME snapshot failed")
    write(scene.path.."/mmr.bin", scene.mmr..string.char(1 - (reference_frame & 1)))
    release(scene)
    pending = nil
    local previous
    if lfs.attributes(scene.dest) then
        previous = unique(scene.frame, "previous")
        assert(os.rename(scene.dest, previous))
    end
    local moved, reason = os.rename(scene.path, scene.dest)
    if not moved and previous then assert(os.rename(previous, scene.dest)) end
    assert(moved, reason)
    mamedump.last_frame = scene.frame
    print(string.format("MAMEDUMP_OK frame=%d bytes=32768 mmr=35", scene.frame))
    if target then machine:exit() else machine:popmessage("Saved scene "..scene.frame) end
end

local function checked(action)
    local ok, err = pcall(action)
    if ok then return end
    if pending then
        local restored, reason = pcall(release, pending)
        if not restored then
            fatal = true
            emu.pause()
            err = tostring(err).."; MAME rollback failed: "..tostring(reason)
        end
    end
    pending, requested = nil, false
    print("MAMEDUMP_ERROR "..tostring(err))
    if target then machine:exit() else machine:popmessage("Scene capture failed") end
end

mkdir(output)
mkdir(work)
mamedump = { capture=function() requested=true end }

emu.register_frame_done(function()
    if fatal or target then return end
    local pressed = machine.input:seq_pressed(key)
    if pressed and not held and not pending then requested = true end
    held = pressed
    if requested and machine.paused and not pending then checked(begin_capture) end
end)

mamedump.notifier = emu.add_machine_frame_notifier(function()
    if fatal then return end
    local frame = screen:frame_number()
    if pending and frame > pending.frame then
        checked(finish_capture)
    elseif not pending and (requested or frame == target) then
        checked(begin_capture)
    end
end)
print("MAMEDUMP_READY wizdfire "..emu.app_version())
