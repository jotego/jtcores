# Game volume

Downloads ROM files with headers of 8 and 68 bytes and checks that
`jtframe_gamevol` takes the volume from the fourth byte before the end of the
header. The gain is the product of that volume and the user's one, with 0x80 as
unity, and saturates at 0xFF. It is unity before the first download.
