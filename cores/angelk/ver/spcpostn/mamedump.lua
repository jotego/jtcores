-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 13-12-2026

if _G.jtangelk_capture then return end
local session = {}
_G.jtangelk_capture = session
io.stdout:setvbuf("no")

local lfs = require("lfs")
local machine = manager.machine
assert(machine.system.name == "spcpostn", "Expected spcpostn")
assert(emu.app_version():match("^0%.282"), "MAME 0.282 is required")
local screen = assert(machine.screens[":screen"])
local program = assert(machine.devices[":maincpu"].spaces.program)
local items = assert(machine.devices[":"].items)
local layout = {
    ram = {
        { tag = ":bgvideoram0", size = 0x400 },
        { tag = ":bgvideoram1", size = 0x400 },
        { tag = ":txvideoram",  size = 0x400 },
        { tag = ":spriteram",   size = 0x100 },
        { tag = ":palette",     size = 0x100 },
        { tag = ":palette_ext", size = 0x100 },
        { addr = 0xef00,        size = 0x100 }
    },
    mmr = {
        { addr = 0xf000, key = "0/m_bgbank", index = 0, count = 2 },
        { addr = 0xf001, item = 258 },
        { addr = 0xf002, key = "0/m_bgbank", index = 1, count = 2 },
        { addr = 0xf003, item = 247 },
        { addr = 0xf004, key = "0/m_txbank" },
        { addr = 0xf005, key = "0/m_layer_ctrl" }
    }
}

for _, region in ipairs(layout.ram) do
    if region.tag then
        region.share = assert(machine.memory.shares[region.tag], "Missing " .. region.tag)
        assert(region.share.size == region.size and region.share.bitwidth == 8,
               "Unexpected RAM layout for " .. region.tag)
    end
end
for _, reg in ipairs(layout.mmr) do
    reg.reader = emu.item(reg.item or assert(items[reg.key], "Missing " .. reg.key))
    assert(reg.reader.size == (reg.item and 4 or 1) and
           reg.reader.count == (reg.item and 256 or reg.count or 1),
           ("Unexpected save item for %04x"):format(reg.addr))
end

local observed_scroll = {}
session.scroll_tap = program:install_write_tap(0xf001, 0xf003, "angelk_scroll_probe",
    function(addr, data, mask)
        if (addr == 0xf001 or addr == 0xf003) and (mask & 0xff) == 0xff then
            observed_scroll[addr] = data & 0xff
        end
    end)
session.post_load = emu.add_machine_post_load_notifier(function()
    observed_scroll = {}
end)

local script_path = debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or "."
local root = os.getenv("SCENEDUMP_ROOT") or script_path
if root:sub(1, 1) ~= "/" then root = lfs.currentdir() .. "/" .. root end
local requested = os.getenv("SCENEDUMP_FRAMES")
local replace = os.getenv("SCENEDUMP_REPLACE") == "1"
local requests, pending = {}, 0
if requested then
    for number in requested:gmatch("%d+") do
        local frame = tonumber(number)
        if not requests[frame] then
            requests[frame] = true
            pending = pending + 1
        end
    end
    assert(pending > 0, "No capture frames")
end

local function mkdir(path)
    if lfs.attributes(path, "mode") ~= "directory" then assert(lfs.mkdir(path)) end
end

local function write_file(path, data)
    local file = assert(io.open(path, "wb"))
    assert(file:write(data))
    assert(file:close())
end

local function serialize(staging)
    local ram = {}
    for _, region in ipairs(layout.ram) do
        for offset = 0, region.size - 1 do
            local value = region.share and region.share:read_u8(offset)
                          or program:read_u8(region.addr + offset)
            ram[#ram + 1] = string.char(value)
        end
    end
    local mmr = {}
    for _, reg in ipairs(layout.mmr) do
        local value = reg.reader:read(reg.index or 0)
        assert(value and value <= 0xff and
               (observed_scroll[reg.addr] == nil or observed_scroll[reg.addr] == value),
               ("Unexpected register value at %04x"):format(reg.addr))
        mmr[#mmr + 1] = string.char(value)
    end
    write_file(staging .. "/dump.bin", table.concat(ram))
    write_file(staging .. "/mmr.bin", table.concat(mmr) .. "\0\0")
    local png = staging .. "/screen.png"
    local err = screen:snapshot(png)
    assert(not err and (lfs.attributes(png, "size") or 0) > 0, "Screen snapshot failed")
end

local busy, serial = false, 0
local function capture(frame)
    local destination = root .. "/scenes/" .. frame
    if lfs.attributes(destination) and not replace then
        for _, name in ipairs({ "dump.bin", "mmr.bin", "screen.png" }) do
            assert((lfs.attributes(destination .. "/" .. name, "size") or 0) > 0,
                   "Incomplete existing capture. Use --replace for " .. destination)
        end
        print("PRESERVED " .. destination)
        return
    end

    busy = true
    local was_paused = machine.paused
    local checkpoint = machine:buffer_save()
    emu.pause()
    local staging
    local ok, message = xpcall(function()
        mkdir(root .. "/scenes")
        mkdir(root .. "/scratch")
        repeat
            serial = serial + 1
            staging = ("%s/scratch/capture-%d-%d-%d"):format(root, frame, os.time(), serial)
        until not lfs.attributes(staging)
        assert(lfs.mkdir(staging))
        serialize(staging)
    end, debug.traceback)
    local restored, restore_error = pcall(function() assert(machine:buffer_load(checkpoint)) end)
    busy = false
    assert(restored, "Capture rollback failed: " .. tostring(restore_error))
    assert(ok, message)

    local previous = staging .. "-previous"
    if lfs.attributes(destination) then
        assert(replace, "Scene already published: " .. destination)
        assert(os.rename(destination, previous))
    end
    local published, error_message = os.rename(staging, destination)
    if not published and lfs.attributes(previous) then assert(os.rename(previous, destination)) end
    assert(published, error_message)
    if not was_paused then emu.unpause() end
    print("CAPTURED spcpostn " .. frame)
end

local function try_capture(frame)
    local ok, message = pcall(capture, frame)
    if not ok then
        emu.pause()
        print("CAPTURE ERROR " .. tostring(message))
        if requested then machine:exit() end
    end
    return ok
end

if not requested then
    local key = machine.input:code_from_token("KEYCODE_BACKSLASH")
    local last_key, manual_pending = false, false
    emu.register_periodic(function()
        local pressed = machine.input:code_pressed(key)
        if pressed and not last_key and not busy then manual_pending = true end
        last_key = pressed
        if manual_pending and machine.paused then
            manual_pending = false
            try_capture(screen:frame_number())
        end
    end)
    emu.register_frame_done(function()
        if not busy and manual_pending then
            manual_pending = false
            try_capture(screen:frame_number())
        end
    end)
else
    emu.register_frame_done(function()
        if busy then return end
        local frame = screen:frame_number()
        if not requests[frame] or not try_capture(frame) then return end
        requests[frame] = nil
        pending = pending - 1
        if pending == 0 then
            local done = os.getenv("SCENEDUMP_DONE")
            if done then write_file(done, "complete\n") end
            machine:exit()
        end
    end)
end
