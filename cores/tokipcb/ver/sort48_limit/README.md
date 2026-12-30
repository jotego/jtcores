# SORT48 physical list limit

The sheet-14 SG0140 model builds a per-line list at physical addresses
16–63. This test checks the displayed 24+24 address permutation and the
48-transfer build limit on both V1B banks. It drives VFIND low while RDCLK
is low, checks that the build address holds through that aperture, and
expects the address to retire on RDCLK rising. An extra transfer and a
carried-low VFIND after ILD2 must not advance the count.

These are captured pin-visible behaviors, not a reconstruction of the
internal NH2/H2_2 equations. No game ROM or captured trace is required.
