# DDR share between the game video and the capture

SymbiYosys suite for `jtframe_mister_ddrshare`. Run it with
`formalunit.sh --install --run modules/jtframe/target/mister/ver/ddrshare_formal`.

- `bus`, unbounded proof: only one client reaches the DDR port at a time and its
  request goes through unchanged; no beat is lost or added; a burst is never
  split by the other client; no read is accepted within a write burst; the
  capture never owns the port while the game has beats or read data pending;
  the port is given back in the cycle after the capture burst ends.
- `line`, unbounded proof: once a line has been measured, the capture does not
  take the port within `GUARD` cycles before or after the start of the
  horizontal blank, and it does not hold it when the blank starts, which is when
  the line-frame buffer reads the next line. If the game is quiet outside that
  window, a waiting capture gets the port in at most `QUIET+2` cycles, so it
  cannot be locked out.
- `cover`: both clients take turns, and the capture owns the port in the active
  line, in the blank and while the game waits.

## Environment

- Both clients hold a request until it is accepted. The game does not read
  during a write burst or while it waits for read data. Bursts have 1 to 128
  beats. While `game_rst` is high the game makes no request.
- The capture client opens bursts of 4 beats and keeps its lock until the last
  one.
- The line has a constant length: 28 to 35 active cycles and 2 to 19 blank ones.
- The DDR is busy for at most `GUARD-7` cycles during a capture burst. This only
  matters to the check at the start of the blank.
- `cover` uses one line length only.
- `QUIET`, `GUARD` and `TW` are reduced to 3, 12 and 6.
