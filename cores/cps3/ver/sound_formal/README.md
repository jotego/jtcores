# CPS3 sound voices

Checks `jtcps3_sound` for any voice, register contents, CPU writes and sample
ROM delay. The properties follow one voice, chosen freely, and compare it with
a model of the MAME voice.

- `voice`: no key on is lost, whatever the cycle it arrives at. The next turn
  of the voice starts at position zero and uses the registers written before
  the key on. The position, the ROM address, the loop and the end of the sample
  match the model, and each ROM read waits for its data.
- `mixer`: the 16 voices are added once per output sample, the sum cannot
  overflow and the output is limited to 16 bits. The volume products are free
  values within the range that `product` proves.
- `product`: value and range of the volume products.
- `cover`: key on during each critical state of the voice, a sample played from
  its start, a loop and an end of sample. The sample period is free here, so
  that the traces are short.

Assumptions: the test starts in reset. `ram.sv` replaces the register memory: a
read returns the stored value, or any value when the CPU writes that register
in the same cycle. The model comparison needs addresses within the 16 MB of
sample ROM and registers that do not change during the turn of the voice.

Not covered: that all voices finish within a sample period, which depends on
the SDRAM, and the differences between MAME and the original chip.
