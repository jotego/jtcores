# Beta lock in jtframe_inputs

Built with `JTFRAME_UNLOCKKEY`. A 32-byte key file goes through the `ioctl_*`
ports of `jtframe_inputs`. The core must unlock with the first four bytes, stay
locked when the key is only in the last four, and ignore the joystick while it
is locked. `../beta_lock` covers the lock module in detail.
