# MiSTer mod byte decode

Writes the MRA mod bytes through `jtframe_mister_dwnld` on index 1 and checks
`core_mod` and `game_vol`. Byte 0 keeps bit 7 (one-player light gun), byte 1
is the game volume and byte 2 fills bits 17:16. A later MRA clears bit 7.
`mod_byte_crt480i` runs the same test with `JTFRAME_CRT480I`, where byte 2
fills bits 18:16.
