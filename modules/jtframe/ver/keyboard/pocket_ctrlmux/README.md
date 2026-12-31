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
