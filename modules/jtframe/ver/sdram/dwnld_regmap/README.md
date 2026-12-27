# jtframe_dwnld per-entry destination tables

Checks `jtframe_dwnld` with `BALUT_MAP=1` on a CPS2-like header table:

| Part of the file          | Destination                                   |
|---------------------------|-----------------------------------------------|
| before entry 0 (head)     | bank 0, offset 0                              |
| entry 0                   | bank 0 at a byte offset (`BALUT_OFS`)         |
| entry 1                   | bank 1                                        |
| entry 2, 32 MB            | banks 2 and 3 in 8 MB turns (`BALUT_ILV`=23)  |
| entry 3                   | absent region: same start as entry 4, never selected |
| entry 4                   | `prom_we` (`BALUT_PROM`), file offset address |

A reference model in the test bench gives the expected bank, address, mask
and data of every byte; the checker compares them with each SDRAM write
(`prog_we` and `sdram_ack`) and each PROM write. The SDRAM part runs twice,
the second time with `sdram_ack` delayed by up to four clock cycles so bytes
wait in the downloader's pending register. A second instance with
`BALUT_REVERSE=0` gets the header table in the other byte order and must
behave identically. The first instance has `SWAB=1`, as *jtframe mem* emits
it, and the second `SWAB=0`, so their byte lanes must be opposite.
