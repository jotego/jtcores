-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 08-12-2026

assert(emu.app_version() == "0.282", "Use MAME 0.282 for this capture binding")
assert(not mamedump, "The scene capture script is already loaded")
local lfs = require("lfs")
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local folder = assert(source:match("^(.*)/[^/]+$"), "Use the absolute startup script path")
local game = assert(folder:match("([^/]+)$"))
local machine = manager.machine
assert(machine.system.name == game, "The capture script path must match the running set")
local screen = assert(machine.screens[":lscreen"])
local view = os.getenv("BACKFI_VIEW") or "left"
assert(view == "left" or view == "right", "BACKFI_VIEW must be left or right")
local snapshot_screen = view == "right" and assert(machine.screens[":rscreen"]) or screen
assert(screen:frame_number() <= 1, "Load mamedump.lua at MAME startup")
local mem = machine.devices[":maincpu"].spaces.program
local output = os.getenv("MAMEDUMP_OUTPUT") or folder.."/scenes"
local work = os.getenv("MAMEDUMP_WORK") or folder.."/scratch/mamedump"
local replace = os.getenv("MAMEDUMP_REPLACE") == "1"

local frames, last_target = {}, nil
for value in (os.getenv("MAMEDUMP_FRAMES") or ""):gmatch("%d+") do
    local frame = tonumber(value)
    frames[frame] = true
    last_target = frame
end

local ram_layout = {
    { name="tile1l", start=0x110000, size=0x1000 },
    { name="tile1r", start=0x114000, size=0x1000 },
    { name="tile2l", start=0x140000, size=0x1000 },
    { name="tile2r", start=0x144000, size=0x1000 },
    { name="rows1l", start=0x120000, size=0x800 },
    { name="rows1r", start=0x124000, size=0x800 },
    { name="rows2l", start=0x150000, size=0x800 },
    { name="rows2r", start=0x154000, size=0x800 },
    { name="ramobjl", start=0x184000, size=0x1000 },
    { name="ramobjr", start=0x18c000, size=0x1000 },
    { name="pal", start=0x160000, size=0x1000 },
}

local function read16_block(address, size)
    local words = {}
    for offset=0,size-2,2 do
        words[#words+1] = string.pack("<I2", mem:read_u32(address + offset*2) & 0xffff)
    end
    return table.concat(words)
end

local mmr_layout = {
    { name="tile1", offset=0, size=16, read=function()
        return read16_block(0x100000, 16)
    end },
    { name="tile2", offset=16, size=16, read=function()
        return read16_block(0x130000, 16)
    end },
    { name="priority", offset=32, size=8, read=function()
        local left, right = mem:read_u32(0x1a8000), mem:read_u32(0x1ac000)
        return string.pack("<I2I2I2I2", left & 0xffff, right & 0xffff, left >> 16, right >> 16)
    end },
    { name="scene", offset=40, size=4, read=function(frame)
        return string.pack("<I4", 1 - (frame & 1))
    end },
}

local function mkdir(path)
    local parent = path:match("^(.*)/[^/]+$")
    if lfs.attributes(path, "mode") == "directory" then return end
    if parent and parent ~= "" then mkdir(parent) end
    assert(lfs.mkdir(path))
end

local function write(path, data)
    local file = assert(io.open(path, "wb"))
    assert(file:write(data))
    assert(file:close())
end

local function capture_state(frame)
    local ram = {}
    for _, block in ipairs(ram_layout) do
        ram[#ram+1] = read16_block(block.start, block.size)
    end
    local mmr, offset = {}, 0
    for _, block in ipairs(mmr_layout) do
        local raw = block.read(frame)
        assert(#raw == block.size and offset == block.offset, "MMR layout mismatch: "..block.name)
        mmr[#mmr+1] = raw
        offset = offset + block.size
    end
    local dump, registers = table.concat(ram), table.concat(mmr)
    assert(#dump == 36864 and #registers == 44, "Scene layout mismatch")
    return { frame=frame, dump=dump, registers=registers }
end

local function unique_path(frame, suffix)
    local directory, index
    index = 0
    repeat
        directory = string.format("%s/%d.%s-%d", work, frame, suffix, index)
        index = index + 1
    until not lfs.attributes(directory)
    return directory
end

local function save(scene)
    local frame = scene.frame
    local dest = output.."/"..frame
    if lfs.attributes(dest) and not replace then
        if last_target then error("Scene already exists: "..dest) end
        machine:popmessage("Scene "..frame.." already exists")
        return
    end

    local temp = unique_path(frame, "pending")
    assert(lfs.mkdir(temp))
    write(temp.."/dump.bin", scene.dump)
    write(temp.."/mmr.bin", scene.registers)
    assert(not snapshot_screen:snapshot(temp.."/screen.png"), "MAME could not save the native snapshot")

    local backup
    if lfs.attributes(dest) then
        backup = unique_path(frame, "previous")
        assert(os.rename(dest, backup))
    end
    local moved, reason = os.rename(temp, dest)
    if not moved and backup then assert(os.rename(backup, dest)) end
    assert(moved, reason)
    mamedump.last_frame = frame
    print(string.format("MAMEDUMP_OK frame=%d bytes=%d mmr=%d", frame, #scene.dump, #scene.registers))
    if not last_target then machine:popmessage("Saved scene "..frame) end
end

mkdir(output)
mkdir(work)
local key = machine.input:seq_from_tokens("KEYCODE_BACKSLASH")
local held, requested, last_rendered = false, false, nil
mamedump = {
    capture=function() requested=true end,

}

emu.register_frame_done(function()
    local ok, err = pcall(function()
        local frame = screen:frame_number()
        if last_target then
            if frames[frame] then
                save(capture_state(frame))
                frames[frame] = nil
                if frame == last_target then machine:exit() end
            end
            return
        end
        if not machine.paused then last_rendered = capture_state(frame) end
        local pressed = machine.input:seq_pressed(key)
        if (requested or (pressed and not held)) and last_rendered then
            save(last_rendered)
            requested = false
        end
        held = pressed
    end)
    if not ok then
        print("MAMEDUMP_ERROR "..tostring(err))
        if last_target then machine:exit() else machine:popmessage("Scene capture failed") end
        requested = false
    end
end)
print("MAMEDUMP_READY game="..game.." mame="..emu.app_version())
