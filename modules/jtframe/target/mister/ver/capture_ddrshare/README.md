# DDR shared by the line-frame buffer and the capture writer

`jtframe_mister_ddrshare` between the real `jtframe_lfbuf_ddr_ctrl` and a
client that behaves like the capture writers (32-beat bursts, lock held from the
request to the last beat). The line timing is that of outrun at 50 MHz, the
slowest clock with the shortest margin. The object engine asks for a new line
write a few cycles after the previous one ends, so the DDR port is as busy as
it can be. The DDR model has random `busy` and read latency.

Checks:

- no burst is mixed with another one, and every beat has its owner's data
- the capture never owns the port while a game burst is open, while read data is
  pending or within the guard time around the start of the horizontal blank
- the line read is accepted without waiting for the capture
- no line read is lost when the line writes start at random times, including those
  that end next to the horizontal blank
- the line data read back is the one written
- at least 7 capture bursts per line get through on average, more than any core
  needs for its video and audio
- a game reset in the middle of a burst does not lock the capture out
