# Single light gun in jtframe_inputs

Built with `JTFRAME_LIGHTGUN`. One `jtframe_inputs` instance has `gun_single`
set, as `core_mod[7]` does for one-player light-gun games; a second one has it
clear.

With `gun_single` set:

- 2P buttons and 2P start reach the 1P inputs, and 1P controls keep working.
  The 2P coin is not merged.
- A new 2P button or start press moves the 1P gun and crosshair to the 2P
  controller; a new 1P press takes them back. A held button does not block
  the other player, coins do not move the gun, simultaneous presses keep the
  current owner, and reset returns the gun to 1P.
- The 2P crosshair stays hidden.

With `gun_single` clear, the outputs stay separate per player.
