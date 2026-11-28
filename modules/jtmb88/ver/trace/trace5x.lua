-- Child script for modules/jtframe/mame/mamedbg.lua. Traces one Namco 5xXX
-- MCU of polepos: one line per instruction with the state before it runs:
--   totalcycles PA PC A X Y SI PIO FLAGS TH TL SB address: disassembly
-- FLAGS bits: 0 ST, 1 ZF, 2 CF, 3 VF, 4 SF, 5 IF (IRQ pin active).
-- Environment: MCU 51..54, TF trace file, NF frames to run, BP address of an
-- early instruction that starts the trace (51: 7e, 52: 17, 53: 7, 54: 6,
-- exerciser: 40), COIN frame at which a coin is inserted (0: never).
-- The trace starts at a breakpoint so that the MCU becomes the debugger's
-- visible CPU, which tracelog needs to resolve the register names.
local dbg = manager.machine.debugger
local MCU = ":" .. (os.getenv("MCU") or "54") .. "xx:mcu"
local NF = tonumber(os.getenv("NF") or "60")
local TF = os.getenv("TF")
local COIN = tonumber(os.getenv("COIN") or "0")
local started = false
local f = 0
dbg:command("focus " .. MCU)
dbg:command("bpset " .. (os.getenv("BP") or "6") .. MCU)
emu.register_periodic(function()
  if not started and dbg.execution_state == "stop" then
    started = true
    dbg:command("bpclear")
    dbg:command("trace "..TF..","..MCU..",noloop,{tracelog \"%d %02X %02X %X %X %X %X %02X %02X %X %X %X \",totalcycles,pa,pc,a,x,y,si,pio,curflags,th,tl,sb}")
    dbg:command("g")
  end
end, "starter")
emu.register_frame_done(function()
  f = f + 1
  if COIN > 0 then
    local fld = manager.machine.ioport.ports[":IN0"].fields["Coin 1"]
    if f == COIN then fld:set_value(1) end
    if f == COIN + 8 then fld:set_value(0) end
  end
  if f == NF then
    dbg:command("trace off,"..MCU)
    MAMEDBG.exit("done")
  end
end, "fd")
dbg:command("g")
