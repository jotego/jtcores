# JTFRAME_LEVER in jtframe_inputs

Built with `JTFRAME_LEVER=3`. Button 3 (joystick bit 6) reaches the game
outputs as the lever level: at rest after reset, flipped by each 1P press in
Toggle mode while 2P keeps its own lever, and following the 2P button in Hold
mode. The other buttons pass through and the dial emulation still sees the
button itself. The dial is stubbed. The lever logic is covered in detail by
`../lever`.
