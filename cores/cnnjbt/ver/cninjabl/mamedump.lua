-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 10-12-2026

assert(emu.app_version() == "0.282", "MAME 0.282 is required")
assert(not mamedump, "mamedump.lua is already loaded")
local lfs = require("lfs")
local machine = manager.machine
assert(machine.system.name == "cninjabl", "Expected cninjabl")
local screen = assert(machine.screens[":screen"])
assert(screen:frame_number() <= 1, "Load mamedump.lua at MAME startup")
local mem = assert(machine.devices[":maincpu"].spaces.program)
local sprite = assert(machine.devices[":spriteram1"])
local buffered = emu.item(assert(sprite.items["0/m_buffered"]))
assert(buffered.size == 2 and buffered.count == 1024, "Sprite buffer size changed")

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local folder = assert(source:match("^(.*)/[^/]+$"), "Use the full startup script path")
local output = os.getenv("MAMEDUMP_OUTPUT") or folder.."/scenes"
local work = os.getenv("MAMEDUMP_WORK") or folder.."/scratch/mamedump"
local replace = os.getenv("MAMEDUMP_REPLACE") == "1"
local target = tonumber(os.getenv("MAMEDUMP_FRAME"))
local key = machine.input:seq_from_tokens("KEYCODE_BACKSLASH")

local blocks = {
    { address=0x19c000, size=0x2000, share=":palette" },
    { address=0x144000, size=0x1000 },
    { address=0x146000, size=0x1000 },
    { address=0x154000, size=0x1000 },
    { address=0x156000, size=0x1000 },
    { address=0x14c000, size=0x0800, share=":pf1_rowscroll" },
    { address=0x14e000, size=0x0800, share=":pf2_rowscroll" },
    { address=0x15c000, size=0x0800, share=":pf3_rowscroll" },
    { address=0x15e000, size=0x0800, share=":pf4_rowscroll" },
}
for _, block in ipairs(blocks) do
    if block.share then
        block.memory = assert(machine.memory.shares[block.share], block.share)
        assert(block.memory.size == block.size, "Share size changed: "..block.share)
    end
end

local pending, fatal, requested, held
local registers = {
    { base=0x140000, words={0,0,0,0,0,0,0,0} },
    { base=0x150000, words={0,0,0,0,0,0,0,0} },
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
    for index=0,1023 do words[#words+1] = string.pack(">I2", buffered:read(index)) end
    local bytes = table.concat(words)
    assert(#bytes == 34816, "Unexpected video dump size")
    return bytes
end

local function hold_video(scene)
    for _, block in ipairs(blocks) do
        scene.taps[#scene.taps+1] = mem:install_write_tap(block.address, block.address+block.size-1,
            "mamedump_ram_"..block.address, function(address) return read_word(block, address-block.address) end)
    end
    for index=0,1023 do mem:write_u16(0x138000+2*index, buffered:read(index)) end
    scene.taps[#scene.taps+1] = mem:install_write_tap(0x138000, 0x1387ff, "mamedump_sprite",
        function(address) return buffered:read((address-0x138000)//2) end)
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
    scene.mmr = table.concat(mmr)
    hold_video(scene)
    requested = false
    if scene.paused then emu.unpause() end
end

local function finish_capture()
    local scene = pending
    local reference_frame = screen:frame_number()
    assert(reference_frame == scene.frame+1, "Missed held video frame")
    assert(dump_video() == scene.dump, "Held video state changed")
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
    print(string.format("MAMEDUMP_OK frame=%d bytes=34816 mmr=33", scene.frame))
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
print("MAMEDUMP_READY cninjabl "..emu.app_version())
