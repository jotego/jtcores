# Pocket controller pairing

Run `simunit-all.sh --only jtframe_pocket_ctrlmux` from the project root after
sourcing `setprj.sh`.

Controllers are assigned to players in the order they first press button A.
The test pairs controller 2 as player 1, controller 1 as player 2, SNAC pad 1
as player 3 and controller 3 as player 4. It checks that the buttons, the
analogue sticks and the analogue enable of each controller reach the player it
was paired to, that unpaired players and SNAC pads read a centred stick, and
that a controller without sticks reads zero after the conversion in
`jtframe_pocket_joystick`.

The SNAC pad then reports sticks: they must reach player 3, the player it was
paired to, and not player 1 (its port number), and the sticks of SNAC pad 2,
which is not paired, must reach no player. When the pad goes back to digital
mode, player 3 reads a centred stick with the enable low.
