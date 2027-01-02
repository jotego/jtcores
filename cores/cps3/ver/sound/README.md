# CPS3 sound voices

Plays voices of `jtcps3_sound` from register writes and checks the mixed output:

- start, end and loop addresses, volume of each channel and pitch step
- key on restarts the voice and key off mutes it
- slow sample ROM reads

The last part sends the key on at each of 64 consecutive clock cycles around
the turn of the voice, with the registers written long before or right before
it. Every sample must play once and complete. The sound effects lost in
[GitHub issue 1539](https://github.com/jotego/jtcores/issues/1539) came from
two of those cycles.
