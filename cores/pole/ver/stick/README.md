# jtpole_stick unit test

ROM-free test of the word that sub1 reads at 7FFE for stick steering. It
checks all 256 stick values with both settings of the Steering DIP switch:
bit 15 is set for Spinner, bits 14-8 are zero and bits 7-0 hold the heading,
0 within the dead zone (+-4) and, beyond it, the square of the stick past the
dead zone times 37/4096, at most 127, with the opposite sign (full right and
left -127/+127, half right -37). The word is registered, so each value is
checked after a clock edge.
