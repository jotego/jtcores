# Beta lock

Built with `JTFRAME_UNLOCKKEY=2882400001` (32'hABCDEF01). The core must unlock
with the first four bytes of `beta.bin` alone, in both the 32-byte files and the
old 4-byte ones. The test also checks that:

- the core is locked at power up and with a wrong key in any of the four bytes
- the key is not accepted at addresses above 3
- writes for other downloads, or without the write strobe, do not change the key
- a wrong file loaded later locks the core again

The `NOKEY` run checks that a core without the macro is never locked.
