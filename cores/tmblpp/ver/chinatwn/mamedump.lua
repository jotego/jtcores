-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 30-11-2026

assert(emu.app_version() == "0.282", "Use MAME 0.282 for this capture binding")
assert(not mamedump, "The scene capture script is already loaded")
local lfs = require("lfs")
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local folder = assert(source:match("^(.*)/[^/]+$"), "Use the absolute startup script path")
local game = assert(folder:match("([^/]+)$"))
local machine = manager.machine
assert(machine.system.name == game, "The capture script path must match the running set")
local screen = assert(machine.screens[":screen"])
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

local tile_size = game == "tumblep" and 0x1000 or 0x2000
local ram_layout = {
    { name="pf1", start=0x320000, size=tile_size, stored=0x2000 },
    { name="pf2", start=0x322000, size=tile_size, stored=0x2000 },
    { name="rs1", share=":pf1_rowscroll", stored=0x800 },
    { name="rs2", share=":pf2_rowscroll", stored=0x800 },
    { name="oram", share=":spriteram", stored=0x800 },
    { name="pal", share=":palette", stored=0x800 },
}
for _, block in ipairs(ram_layout) do
    if block.share then
        block.memory = assert(machine.memory.shares[block.share], "Missing "..block.share)
        assert(block.memory.size == block.stored, "Size changed for "..block.share)
    end
end

local control = {0, 0, 0, 0, 0, 0, 0, 0}
local mmr_layout = {
    { name="deco16", offset=0, size=16, read=function()
        return string.pack("<I2I2I2I2I2I2I2I2", table.unpack(control))
    end },
    { name="video_scene", offset=16, size=4, read=function(frame)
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
        local words = {}
        if block.memory then
            for offset=0,block.stored-2,2 do
                words[#words+1] = string.pack(">I2", block.memory:read_u16(offset))
            end
        else
            for offset=0,block.size-2,2 do
                words[#words+1] = string.pack(">I2", mem:read_u16(block.start+offset))
            end
            words[#words+1] = string.rep("\0", block.stored-block.size)
        end
        ram[#ram+1] = table.concat(words)
    end
    local mmr, offset = {}, 0
    for _, block in ipairs(mmr_layout) do
        local raw = block.read(frame)
        assert(#raw == block.size and offset == block.offset, "MMR layout mismatch: "..block.name)
        mmr[#mmr+1] = raw
        offset = offset + block.size
    end
    local dump, registers = table.concat(ram), table.concat(mmr)
    assert(#dump == 24576 and #registers == 20, "Scene layout mismatch")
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
    assert(not screen:snapshot(temp.."/screen.png"), "MAME could not save the native snapshot")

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
    control_tap=mem:install_write_tap(0x300000, 0x30000f, "tmblpp_capture_control",
        function(address, value, mask)
            local index = ((address-0x300000)//2)+1
            control[index] = (control[index] & ~mask) | (value & mask)
        end),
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
