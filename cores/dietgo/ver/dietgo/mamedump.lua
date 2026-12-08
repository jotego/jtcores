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
assert(game == "dietgo" and machine.system.name == game, "This binding requires the Diet Go Go parent set")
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

local definitions = {
    {"../../cfg/mem.yaml", "068cba969c426d674e26779aff6bd76330ae01f5714ad5b6cf7a887c48ddd6e8"},
    {"../../cfg/mmr.yaml", "c155d8916917f4f8898efc19a2c52ab2f49a569bd961555352f04f56c75321dd"},
    {"../../../cninja/cfg/mmr.yaml", "2e7469ed885d2e0be7f3c46c5333f778930915ed62edae882d3a47dc22b435d4"},
}
local function quote(path)
    return "'" .. path:gsub("'", "'\\''") .. "'"
end
for _, entry in ipairs(definitions) do
    local path = folder.."/"..entry[1]
    local pipe = assert(io.popen("shasum -a 256 < "..quote(path), "r"))
    local checksum = pipe:read("*a"):match("^(%x+)")
    assert(pipe:close() and checksum == entry[2], "Scene definition changed: "..path)
end

local pf1, pf2, control = {}, {}, {}
local ram_layout = {
    { name="pf1", address=0x210000, data=pf1, size=0x2000, stored=0x2000 },
    { name="pf2", address=0x212000, data=pf2, size=0x2000, stored=0x2000 },
    { name="rs1", share=":pf1_rowscroll", size=0x800, stored=0x800 },
    { name="rs2", share=":pf2_rowscroll", size=0x800, stored=0x800 },
    { name="objram", share=":spriteram", size=0x800, stored=0x800 },
    { name="palhi", share=":palette", size=0x600, stored=0x800, stride=4, lane=0 },
    { name="pallo", share=":palette", size=0x600, stored=0x800, stride=4, lane=2 },
}
local taps = {}
local function shadow(address, size, name, data)
    for i=1,size//2 do data[i] = 0 end
    taps[#taps+1] = mem:install_write_tap(address, address+size-1, "dietgo_"..name,
        function(offset, value, mask)
            local index = (offset-address)//2+1
            data[index] = (data[index] & ~mask) | (value & mask)
        end)
end
for _, block in ipairs(ram_layout) do
    if block.share then
        block.memory = assert(machine.memory.shares[block.share], "Missing "..block.share)
        assert(block.memory.size == block.size//2*(block.stride or 2), "Size changed for "..block.share)
    else
        shadow(block.address, block.size, block.name, block.data)
    end
end
shadow(0x200000, 16, "control", control)
local mmr_layout = {
    { name="deco16ic", offset=0, size=16, read=function()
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
        for i=0,block.size//2-1 do
            local value = block.memory and block.memory:read_u16(i*(block.stride or 2)+(block.lane or 0))
                          or block.data[i+1]
            words[#words+1] = string.pack(">I2", value)
        end
        words[#words+1] = string.rep("\0", block.stored-block.size)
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
    assert(#dump == 26624 and #registers == 20, "Scene layout mismatch")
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
local valid = true
mamedump = {
    capture=function() requested=true end,
    taps=taps,
    load_notifier=emu.add_machine_post_load_notifier(function()
        valid = false
        last_rendered = nil
        print("MAMEDUMP_ERROR Restart MAME after loading a save state to reinitialize the video write taps")
    end),
}

emu.register_frame_done(function()
    local ok, err = pcall(function()
        if not valid then
            if last_target then error("Reloaded save state invalidated the capture") end
            return
        end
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
