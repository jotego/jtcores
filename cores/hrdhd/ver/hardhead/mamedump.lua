-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 08-12-2026

local lfs = require("lfs")
local machine = manager.machine
assert(machine.system.name == "hardhead", "Expected the original hardhead set")
assert(emu.app_version() == "0.282", "Hard Head capture requires MAME 0.282")
local screen = assert(machine.screens[":screen"])
local cpu = assert(machine.devices[":maincpu"])
local program = assert(cpu.spaces.program)
local board = assert(machine.devices[":"])
local flip_item = assert(board.items["0/m_flip_screen_x"], "Missing SunA flip state")
local saved_flip = emu.item(flip_item)
assert(screen:frame_number() <= 1, "Load mamedump.lua as a MAME startup script")
io.stdout:setvbuf("no")

local source = debug.getinfo(1, "S").source:sub(2)
local path = source:match("^(.*)/[^/]+$") or "."
if path:sub(1, 1) ~= "/" then path = lfs.currentdir() .. "/" .. path end
local scratch = path .. "/scratch"
local scenes = path .. "/scenes"
local requested = os.getenv("HRDHD_CAPTURE_FRAMES")
local replace = os.getenv("HRDHD_CAPTURE_REPLACE") == "1"
local requests, remaining = {}, 0
if requested then
    for token in requested:gmatch("%S+") do
        local frame = math.tointeger(tonumber(token))
        assert(frame and frame > 0, "Invalid capture frame " .. token)
        if not requests[frame] then
            requests[frame], remaining = true, remaining + 1
        end
    end
    assert(remaining > 0, "No frames requested")
end

local layout = {
    { name = "spriteram.bin", address = 0xe000, size = 0x2000 },
    { name = "paletteram.bin", address = 0xd800, size = 0x0200 },
    { name = "mmr.bin", address = 0xdb80, size = 4, flip_mask = 0x04 }
}
local control = layout[#layout]
local function quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
local function sha256(file)
    local stream = assert(io.popen("shasum -a 256 " .. quote(file), "r"))
    local line = stream:read("*l") or ""
    assert(stream:close(), "Cannot read scene definition " .. file)
    return line:match("^(%x+)")
end
local cfg = path .. "/../../cfg/"
assert(sha256(cfg .. "mem.yaml") == "891fb0174fd8f1f5916b91dce95815bfae7b1a18b0a9027421cd3ee026a7193d",
       "mem.yaml changed; review the Hard Head RAM capture binding")
assert(sha256(cfg .. "mmr.yaml") == "408adcbedf6d333b62593031cd7edc40aed981a79c98aaad05bdf806ccac95fa",
       "mmr.yaml changed; review the Hard Head register capture binding")
assert(lfs.attributes(path .. "/../game/rest2bin.sh", "mode") == "file", "Missing Hard Head restore hook")

local function mkdir(directory)
    if lfs.symlinkattributes(directory, "mode") == "directory" then return end
    assert(lfs.mkdir(directory))
end
local function write(file, contents)
    local out = assert(io.open(file, "wb"))
    assert(out:write(contents))
    assert(out:close())
end
local function make_stage()
    mkdir(scratch)
    local process = assert(io.popen("mktemp -d " .. quote(scratch .. "/hardhead-scene.XXXXXX"), "r"))
    local directory = process:read("*l")
    assert(process:close() and directory, "Could not create capture staging folder")
    return directory
end
local function read_region(region)
    local bytes = {}
    for i = 0, region.size - 1 do
        bytes[i + 1] = string.char(program:read_u8(region.address + i))
    end
    return table.concat(bytes)
end

local pending, key_held, manual_requested, failed = nil, false, false, false
local flip_byte, flip_known = 0, true
local observer = program:install_write_tap(control.address, control.address, "capture_control",
    function(_, data, mask)
        if not pending then
            flip_byte = ((flip_byte & ~mask) | (data & mask)) & 0xff
            flip_known = true
        end
    end)
local reset_sub = emu.add_machine_reset_notifier(function()
    if not pending then flip_byte, flip_known = 0, true end
end)
local load_sub = emu.add_machine_post_load_notifier(function()
    if not pending then flip_known = false end
end)

local function restore(scene)
    if scene.restored then return end
    for _, tap in ipairs(scene.taps) do tap:remove() end
    scene.taps = {}
    assert(machine:buffer_load(scene.checkpoint), "State restore failed")
    assert(screen:frame_number() == scene.frame and cpu.state.PC.value == scene.pc,
           "Capture did not restore the original frame and PC")
    for i = 1, #layout - 1 do
        assert(read_region(layout[i]) == scene.ram[i], "Restore changed " .. layout[i].name)
    end
    assert((saved_flip:read(0) ~= 0) == ((scene.control & control.flip_mask) ~= 0), "Restore changed screen flip")
    flip_byte = scene.control
    if scene.paused then emu.pause() else emu.unpause() end
    scene.restored = true
end

local files = { ["dump.bin"] = true, ["mmr.bin"] = true, ["screen.png"] = true }
local function publish(scene)
    mkdir(scenes)
    local destination = scenes .. "/" .. scene.frame
    local lock = destination .. ".lock"
    assert(lfs.mkdir(lock), "Scene is being written: " .. destination)
    local ok, err = pcall(function()
        local existing = lfs.symlinkattributes(destination, "mode")
        if existing and not replace then
            print("PRESERVED " .. destination)
            return
        end
        local previous = scene.stage .. "-previous"
        if existing then
            assert(existing == "directory", "Scene destination is not a directory: " .. destination)
            for name in lfs.dir(destination) do
                if name ~= "." and name ~= ".." then
                    assert(files[name] and lfs.symlinkattributes(destination .. "/" .. name, "mode") == "file",
                           "Replacement would overwrite unrelated data in " .. destination)
                end
            end
            assert(os.rename(destination, previous))
        end
        local renamed, message = os.rename(scene.stage, destination)
        if not renamed then
            if existing then assert(os.rename(previous, destination)) end
            error(message)
        end
        if existing then
            for name in pairs(files) do os.remove(previous .. "/" .. name) end
            assert(lfs.rmdir(previous))
        end
        print("CAPTURED hardhead " .. scene.frame)
    end)
    assert(lfs.rmdir(lock))
    assert(ok, err)
end

local function complete(frame)
    if not requested then return end
    requests[frame], remaining = nil, remaining - 1
    if remaining == 0 then
        write(assert(os.getenv("HRDHD_CAPTURE_DONE")), "complete\n")
        machine:exit()
    end
end

local function begin_capture(frame)
    if lfs.symlinkattributes(scenes .. "/" .. frame, "mode") and not replace then
        print("PRESERVED " .. scenes .. "/" .. frame)
        complete(frame)
        return
    end
    assert(flip_known, "Screen-control byte is unknown after loading a state; capture after the next control write")
    assert((saved_flip:read(0) ~= 0) == ((flip_byte & control.flip_mask) ~= 0), "Screen-control write shadow is out of sync")
    local scene = {
        frame = frame, pc = cpu.state.PC.value, paused = machine.paused,
        stage = make_stage(), checkpoint = machine:buffer_save(), control = flip_byte,
        taps = {}, ram = {}
    }
    pending = scene
    for i = 1, #layout - 1 do
        local region = layout[i]
        local contents = read_region(region)
        scene.ram[i] = contents
        scene.taps[#scene.taps + 1] = program:install_write_tap(region.address, region.address + region.size - 1,
            "hold_" .. region.name, function(address)
                return contents:byte(address - region.address + 1)
            end)
    end
    scene.taps[#scene.taps + 1] = program:install_write_tap(control.address, control.address, "hold_control",
        function() return scene.control end)
    write(scene.stage .. "/dump.bin", table.concat(scene.ram))
    write(scene.stage .. "/" .. control.name, string.char(scene.control) .. string.rep("\0", control.size - 1))
    if scene.paused then emu.unpause() end
end

local function finish_capture(frame)
    local scene = pending
    if frame == scene.frame then return end
    assert(frame == scene.frame + 1, "Unexpected video boundary during Hard Head capture")
    for i = 1, #layout - 1 do
        assert(read_region(layout[i]) == scene.ram[i], "Video state changed during capture: " .. layout[i].name)
    end
    assert((saved_flip:read(0) ~= 0) == ((scene.control & control.flip_mask) ~= 0), "Screen flip changed during capture")
    local screenshot = scene.stage .. "/screen.png"
    assert(not screen:snapshot(screenshot) and (lfs.attributes(screenshot, "size") or 0) > 0,
           "Native MAME snapshot failed")
    restore(scene)
    pending = nil
    publish(scene)
    complete(scene.frame)
end

local function checked(callback, frame)
    local ok, err = xpcall(callback, debug.traceback, frame)
    if ok then return end
    local recovered = true
    if pending and not pending.restored then
        local restore_error
        recovered, restore_error = pcall(restore, pending)
        if not recovered then err = err .. "\nCapture rollback failed: " .. tostring(restore_error) end
    end
    pending = nil
    print("CAPTURE ERROR " .. err)
    if requested then
        failed = true
        machine:exit()
    elseif not recovered then
        failed = true
        emu.pause()
    end
end

local key = machine.input:code_from_token("KEYCODE_BACKSLASH")
local function key_down() return machine.input:code_pressed(key) end
emu.register_periodic(function()
    if requested or failed then return end
    local pressed = key_down()
    if pressed and not key_held and not pending then manual_requested = true end
    key_held = pressed
    if manual_requested and machine.paused then
        manual_requested = false
        checked(begin_capture, screen:frame_number())
    end
end)
local frame_sub = emu.add_machine_frame_notifier(function()
    if failed then return end
    local frame = screen:frame_number()
    if pending then
        checked(finish_capture, frame)
    elseif (requested and requests[frame]) or manual_requested then
        manual_requested = false
        checked(begin_capture, frame)
    end
end)
_G.hrdhd_capture_handles = { observer, reset_sub, load_sub, frame_sub }
if not requested then print("Hard Head scene capture ready. Press Backslash to save the current scene.") end
