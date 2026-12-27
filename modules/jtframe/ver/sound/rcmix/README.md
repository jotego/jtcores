# Mixer gain and peak indication

Run `simunit.sh` here to check both stereo lanes at the clipping boundaries
with and without boost. A half-volume case checks the least significant bit.
A channel that saturates before attenuation must still assert the peak flag.
