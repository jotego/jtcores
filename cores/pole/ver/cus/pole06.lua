-- SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
-- SPDX-License-Identifier: GPL-3.0-or-later
-- MAME autoboot script: logs every Z80 access to the 06XX (9000-9FFF), the
-- LS259 8E writes (A000-A007), the ADC0804 accesses (I/O 00), the Z80 NMI
-- entries and the input changes made by the script, for jtpole_cus benches.
--
-- Environment:
--   LOG   output file (required)
--   NF    frames to run (default 1300)
--   COIN  frame of a coin 1 insertion, 0 = never (default 700)
--   GAS   frame at which the gas pedal is pressed to 0x90, 0 = never (default 900)
--   STEER frame at which the steering sweep starts, 0 = never (default 1000)
--         The dial moves +SRATE per frame for 40 frames, then -SRATE per frame
--         for 80 frames and back +SRATE for 40 frames.
--   SRATE steering units per frame (default 2)
--   EXTRA frame at which the other inputs start, 0 = never (default 0):
--         brake button held for 20 frames (the pedal ramps by 0x10 per frame
--         up to 0x90 and back, as jtpole_pedal does), coin 2 at +30, service
--         coin at +45 (8 frames each), gear button at +60 and +80 (4 frames)
--   DSWA, DSWB  DIP switch values (hex), MAME defaults if unset
--   MCU   1: also log the 52XX and 54XX outputs (slower)
--
-- error.log (needs -debug -debugger none -log), times in Z80 cycles:
--   W <cyc> <addr> <data> Z80 write to 9000-9FFF or A000-A007
--   R <cyc> <addr> <data> Z80 read from 9000-9FFF, data returned
--   Y <cyc> <data> <pc>   Z80 read from A000 (READY: bit 3 is the ADC /INTR)
--   N <cyc>               Z80 at 0066 (NMI entry)
--   AW <cyc>              OUT (00): ADC0804 conversion start
--   AR <cyc> <data>       IN  (00): ADC0804 result
-- LOG, times in ps since power-up:
--   I <t> <tag> <value>   input set by this script (hex): coin, accel, steer,
--                         brake (button), coin2, service, gear (1 = pressed)
--   F <t> <frame>         end of frame
--   D <dswa> <dswb>       DIP switches read at the end of frame 3
-- mklog.py merges both into the bench stimulus.
--
-- Run (headless, fresh NVRAM):
--   LOG=lua.log env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy \
--   SDL_AUDIODRIVER=dummy timeout 5m mame polepos -video none -sound none \
--   -nothrottle -skip_gameinfo -autoboot_delay 0 -nvram_directory <empty> \
--   -cfg_directory <empty> -debug -debugger none -log \
--   -autoboot_script pole06.lua
local LOG = assert(os.getenv("LOG"), "LOG not set")
local NF = tonumber(os.getenv("NF") or "1300")
local COIN = tonumber(os.getenv("COIN") or "700")
local GAS = tonumber(os.getenv("GAS") or "900")
local STEER = tonumber(os.getenv("STEER") or "1000")
local SRATE = tonumber(os.getenv("SRATE") or "2")
local EXTRA = tonumber(os.getenv("EXTRA") or "0")

local out = assert(io.open(LOG, "w"))
local machine = manager.machine
local ports = machine.ioport.ports

local function now()
  local t = machine.time
  return t.seconds * 1000000000000 + t.attoseconds // 1000000
end

local function line(fmt, ...)
  out:write(string.format(fmt, ...), "\n")
end

-- Z80 accesses are logged by debugger watchpoints with the Z80 cycle count
-- (totalcycles at 3.072 MHz) to error.log; machine.time inside a memory tap
-- is the start of the scheduler time slice, too coarse for the benches.
local dbg = machine.debugger
local function z80(cmd) dbg:command(cmd) end
-- no focus command: it would ignore the MCUs. The Z80 is the visible CPU
z80('wpset 9000,1000,w,1,{logerror "W %d %04X %02X %04X\\n",totalcycles,wpaddr,wpdata,curpc; g}')
z80('wpset 9000,1000,r,1,{logerror "R %d %04X %02X %04X\\n",totalcycles,wpaddr,wpdata,curpc; g}')
z80('wpset a000,8,w,1,{logerror "W %d %04X %02X %04X\\n",totalcycles,wpaddr,wpdata,curpc; g}')
z80('wpset a000,1,r,1,{logerror "Y %d %02X %04X\\n",totalcycles,wpdata,curpc; g}')
z80('bpset 66,1,{logerror "N %d\\n",totalcycles; g}')
z80('wpset 0:io,1,w,1,{logerror "AW %d %04X\\n",totalcycles,curpc; g}')
z80('wpset 0:io,1,r,1,{logerror "AR %d %02X %04X\\n",totalcycles,wpdata,curpc; g}')
-- Sound MCU outputs (MCU=1), MCU machine cycles. Addresses from the MAME
-- disassembly of 52xx.bin and 54xx.bin; curflags bit 2 is CF. A breakpoint
-- action runs in the context of the visible CPU (the Z80), so the condition,
-- which runs in the MCU context, copies the MCU values to temp0-temp3 first
--   P51 <cyc> <A>         51XX OUTP (coin counters: bit 3 CC1, bit 2 CC2, active low)
--   P52 <cyc> <A>         52XX OUTP (DAC value)
--   O54 <cyc> <CF> <A>    54XX OUTO: CF=0 out0 (O0-O3), CF=1 out1 (O4-O7)
--   S54 <cyc> <Y>, R54 <cyc> <Y>   54XX SETR / RSTR
--   U54 <cyc> <Y> <A>     54XX OUT (Y=1: out2 on R4-R7)
local function mcubp(addr, cpu, fmt, args)
  z80("bpset " .. addr .. ":" .. cpu .. ":mcu,((temp0=totalcycles)|(temp1=a)|(temp2=y)|" ..
    "(temp3=(curflags>>2)&1)|1),{logerror \"" .. fmt .. "\\n\",temp0," .. args .. "; g}")
end
if os.getenv("MCU") == "1" then
  for _, a in ipairs({ "172", "24c" }) do mcubp(a, "51xx", "P51 %d %X", "temp1") end
  for _, a in ipairs({ "5", "20" }) do mcubp(a, "52xx", "P52 %d %X", "temp1") end
  for _, a in ipairs({ "2e", "3c", "9f" }) do mcubp(a, "54xx", "O54 %d %X %X", "temp3,temp1") end
  for _, a in ipairs({ "30", "a3" }) do mcubp(a, "54xx", "S54 %d %X", "temp2") end
  for _, a in ipairs({ "39", "a6" }) do mcubp(a, "54xx", "R54 %d %X", "temp2") end
  mcubp("104", "54xx", "U54 %d %X %X", "temp2,temp1")
end
z80("g")

local function set_field(port, name, v, tag)
  ports[port].fields[name]:set_value(v)
  line("I %d %s %X", now(), tag, v)
end

local function set_dsw(port, var)
  local v = os.getenv(var)
  if not v then return end
  v = tonumber(v, 16)
  for _, fld in pairs(ports[port].fields) do fld.user_value = v & fld.mask end
end
set_dsw(":DSWA", "DSWA")
set_dsw(":DSWB", "DSWB")

local f = 0
local steer = 0
local brake, brake_on = 0, false
emu.register_frame_done(function()
  f = f + 1
  line("F %d %d", now(), f)
  if f == 3 then
    line("D %02X %02X", ports[":DSWA"]:read(), ports[":DSWB"]:read())
  end
  if COIN > 0 then
    if f == COIN then set_field(":IN0", "Coin 1", 1, "coin") end
    if f == COIN + 8 then set_field(":IN0", "Coin 1", 0, "coin") end
  end
  if GAS > 0 and f == GAS then set_field(":ACCEL", "P1 Pedal 1", 0x90, "accel") end
  if STEER > 0 and f >= STEER and f < STEER + 160 then
    local k = f - STEER
    if k < 40 or k >= 120 then steer = steer + SRATE else steer = steer - SRATE end
    steer = steer & 0xff
    set_field(":STEER", "Dial", steer, "steer")
  end
  if EXTRA > 0 then
    local k = f - EXTRA
    if k == 0 then brake_on = true; line("I %d brake 1", now()) end
    if k == 20 then brake_on = false; line("I %d brake 0", now()) end
    if k >= 0 and k < 40 then
      brake = brake_on and math.min(0x90, brake + 0x10) or math.max(0, brake - 0x10)
      ports[":BRAKE"].fields["P1 Pedal 2"]:set_value(brake)
    end
    if k == 30 then set_field(":IN0", "Coin 2", 1, "coin2") end
    if k == 38 then set_field(":IN0", "Coin 2", 0, "coin2") end
    if k == 45 then set_field(":IN0", "Service 1", 1, "service") end
    if k == 53 then set_field(":IN0", "Service 1", 0, "service") end
    if k == 60 or k == 80 then set_field(":IN0", "Gear Change", 1, "gear") end
    if k == 64 or k == 84 then set_field(":IN0", "Gear Change", 0, "gear") end
  end
  if f == NF then
    out:close()
    machine:exit()
  end
end, "pole06")
