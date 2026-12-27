# CPS2 high-score persistence

The optional MiSTer variants use revision-specific M68000 ROM patches to save
and restore rankings through the CPS2 serial EEPROM. The patched game saves
after the native ranking update and restores after the native ranking
initializer. Its existing settings routines use the same serial port.

The hooks jump to a read-only 4 KiB PROM at `$500000–$500FFF`. JTFRAME
appends the assembled code as the `scorecode` region after the QSound
firmware. CPS2 downloads that region to BRAM and reads it in CPU byte
order, outside the decryption path.

The core has one 2 KiB EEPROM with 1,024 16-bit words. Stock ROMs
use 93C46 commands and address only the first 128 bytes. MRAs with the
score PROM use 93C86 commands and can access the full EEPROM. Its settings
occupy words `$000–$03F`. The ranking record starts at word `$040` and uses
word `$3FF` for its commit marker. The ROM patch validates the format and CRC
before applying any saved rankings. A blank extension keeps the game's
default ranking.

MiSTer exports the low byte of each EEPROM word first. The stock and
high-score MRAs have distinct names, so they also have distinct `.nvm` files.
To import settings from a stock save, copy its 128-byte `.nvm` file to
the variant's matching filename. The variant starts with the existing
settings and the game's default ranking.

## Build and package

Both types of MiSTer MRA use the standard `jtcps2.rbf`. MiST, SiDi and
Pocket use the original 128-byte EEPROM implementation. Build the MiSTer
core from the repository root.

```sh
set --
source ./setprj.sh
jtcore cps2 -mr --nodbg
```

Generate the stock MRAs and optional variants with JTFRAME. This reads the
checked-in TOML patches and score binaries. Use `--skipROM` to generate MRAs
without ROM archives or the assembler.
The stock MRA still saves 128 bytes. The high-score MRA saves 2 KiB with
the same 128-byte settings prefix. MiSTer loads defaults and saved NVRAM
before the program.

```sh
jtframe mra cps2 --skipROM --skipPocket
```

For a score variant in `jtsim`, generate its `.rom` and use
`-mister -load -setname <set>-high-scores`. The download enables the score
PROM and selects the 93C86 protocol.

## Supported Street Fighter II revisions

| Profile | Stock MRA revision | Ranking RAM | Best score RAM |
| --- | --- | --- | --- |
| `ssf2t` | Super Street Fighter II Turbo, World 940223 | `$FFD6A2` | `$FFD71A` |
| `hsf2` | Hyper Street Fighter II, USA 040202 | `$FFD454` | `$FFD4CC` |
| `ssf2` | Super Street Fighter II, World 931005 | `$FFD5A2` | `$FFD61A` |

Each title saves six eight-byte ranking rows and the separate four-byte best
score. The stored record has a format version, profile ID, payload length and
CRC-16/CCITT-FALSE over the header fields and their 52-byte payload. The save
routine invalidates the commit marker before writing and sets it after the
record is complete.

Six same-width ROM edits per title extend the native command framing to
13 bits. The original settings address masks still select the first 64
words. The score routines use the same command sender and the native flag
that serializes access to the EEPROM pins.

## Street Fighter Alpha games

The `sfa` profile targets Europe 950727. It saves 12 bytes from each
of ten ranking rows and leaves the ordinal prefix to native initialization.
When both players qualify, the game finishes both name entries before the
patch commits the 120-byte EEPROM record.

The `sfa2` and `sfz2al` profiles target Europe 960229 and Asia 960826.
They save both native 80-byte ranking tables, the 64-byte champion history
and its separate two-byte word. The 226-byte payload uses profile IDs 13
and 14. Both completion hooks run after the game's rank and name handling.
The restore path validates packed BCD scores, four glyph IDs, character
IDs and palette indices before writing the tables to game RAM.

The EEPROM helpers use the game's existing port and busy flag. The
settings routines stay within the first 64 words and the score routines
stream the payload a word at a time.

The `sfa3` profile targets Europe 980904. Its 1,893-byte payload stores
all 174 native ranking rows. The save hook waits for name entry on both
sides when both players qualify, then commits the table once. The restore
routine validates the complete record before copying any rows to RAM.

## Marvel games

The `msh` profile targets Europe 951024. It saves all 160 native bytes
across the score, streak and time tables, including the sixth initialized
time row. The time validator uses the stock formatter's reachable
fractions.

The `mshvsf` and `mvsc` profiles target Europe 970625 and Europe 980123.
Their two native five-row tables use 100 bytes in total, including the
separate winning-streak rankings. The restore routine validates the native score,
streak, portrait, mode and name fields before copying restored rows.

The `xmvsf` profile targets Europe 961004. It saves both 50-byte rankings,
including the two opaque row bytes left by the native sort. It uses the
same save and restore flow with its own character ID and glyph ranges.

The `xmcota` profile targets Europe 950331. Its 40-byte record stores the
five scores and the five groups of initials and statistics from the two
native arrays. The score validator checks the native zero units digit.

## Mahjong games

The `choko` profile targets Japan 010820. It records five ten-byte rows
with a seven-digit packed BCD score, three glyphs, the native fourth cell,
character selector and game mode. The name completion hook handles the
game's filtered name and the native idle, confirm and end exits.

The `jyangoku` profile targets Japan 990527. It preserves 12 bytes from
each of five rows, including initials, the seven-digit score and the
four-byte context field. The native initializer supplies the four
transient bytes omitted from each row.

## Quiz Nanairo Dreams

The `qndream` profile targets Japan 960826. Its 220-byte record stores
all ten ranking rows, including four 16-bit Japanese glyphs per row and
the native player or campaign metadata. The staging row is scratch space.

## Ring of Destruction

The `ringdest` profile targets Europe 940902. The 88-byte record stores
all eleven campaign ranking rows in the order shown by the game. The
save checks that each live ranking pointer identifies a distinct native
row. The restore writes those rows in order using the pointer table
installed by the game's initializer.

## Darkstalkers games

The `dstlk` and `nwarr` profiles target Europe 940705 and Europe 950316.
Each 72-byte record stores five rankings and the independent best-score
display row. The shared validator checks both score fields and the name
cells. The native settings and score routines use the same serial pins.

The `vsav` profile targets Vampire Savior Europe 970519. The 320-byte
record keeps both ranking tables and all sixteen indexed best scores.
The save waits for both players to finalize their names when both rank.

The `vhunt2` and `vsav2` profiles target Japan 970929 and Japan 970913.
Each stores 448 bytes across the two six-row tables and 32 indexed best
results. The restore validates the siblings' character IDs, including
their random and alternate selections, before writing the tables to RAM.

## Cyberbots

The `cybots` profile targets Europe 950424. Its 80-byte record stores all
five ranking rows with initials, the best win streak and combo, and the
native pilot and mech identifiers. The save runs after the stock editor
finalizes the name and updates the row.

## Mighty! Pang

The `mpang` profile targets Europe 001010. It stores all 60 native
eight-byte rows across three ranking tables. It commits the 480-byte
record after name entry, waiting for the second player when both players
are entering qualifying scores.

## 19XX and 1944

The `19xx` profile targets Europe 960104. It saves ten ranking rows,
eight lead-run percentages and the separate best score, for 140 bytes.
The score hook runs when the shared ranking presentation clears the
flags on completed rows. It commits both finalized names together when
both seats make the table.

The `1944` profile targets Europe 000620. It stores the ten scores, both
metadata arrays, all initials and the running best, for 184 bytes. It
saves after the original qualification and initials write. The score
writer follows the game's serial ready timing and releases the EEPROM
and returns to the game if readiness times out.

## Dimahoo

The `dimahoo` profile targets Europe 000121. It stores all five visible
ranking entries in 60 bytes, including names, characters, stages and
item counts. The native editor writes four name bytes, and the renderer
uses the first three. The stock initializer also fills five extra rows
that the ranking display and insertion routines leave unused.

## Eco Fighters

The `ecofghtr` profile targets World 931203. It keeps ten rankings and
the running best in 104 bytes. The game saves after its initials filter
and defers while the other seat is editing a score. The ROM coordinates
the game's interrupt-driven cabinet output with the serial transfer.

## Alien vs. Predator

The `avsp` profile targets Europe 940520. It keeps all 50 rankings in a
600-byte record. The original initializer supplies the four ordinal
bytes per row. The ROM saves after the final initials write once the
other eligible name editors have finished.

## Giga Wing

The `gigawing` profile targets USA 990222. It stores all twenty rankings
in 360 bytes, including both halves of each packed score, initials,
pilots and stages. Both players use the same save hook after the native
initials write. The original code rebuilds the displayed best from the
first ranked score and the active players.

## Progear

The `progear` profile targets USA 010117. It stores all five rankings,
their three metadata arrays and the independent best score in 94 bytes.
The save waits for the native editor to replace both player markers
with finalized initials.

## Puzz Loop 2

The `pzloop2` profile targets Europe 010302. It saves ten rankings
each for Stage, Panic and Power. The 720-byte record keeps the scores,
initials and mode results. The native initializer fills the ordinal
cells and trailing spaces before the ROM restores the ranking record.

## Super Puzzle Fighter II Turbo and Super Gem Fighter Mini Mix

The `spf2t` profile targets Europe 960529 and stores the five-row,
80-byte ranking. The `sgemf` profile targets USA 970904 and stores two
five-row rankings for score and wins, for 160 bytes. Both defer the
score write while the other seat can still edit a retained entry.

## Battle Circuit

The `batcir` profile targets Europe 970319. It keeps all twenty native
ranking rows with their name, score, character and stage fields, for
280 bytes. It commits the table after the game completes a qualifying
insertion and writes its final rank and campaign flag.

## Armored Warriors and Mars Matrix

The `armwar` profile targets Europe 941024. It stores all 50 native
rows in 600 bytes. The save waits while a ranking row still belongs to
an active name editor.

The `mmatrix` profile targets USA 000412. Its 326-byte record preserves
twenty native rows and the separate six-byte best score. The patch adapts
the game's serial sender and restores the record after both original
initializers have run.

## Dungeons & Dragons

The `ddtod` profile targets Tower of Doom, Europe 940412. It stores all
30 displayed rows in 480 bytes and saves when a new entry makes the
table. The restore clears the flag that highlights a new entry on its
first display and preserves the native crown.

The `ddsom` profile targets Shadow over Mystara, Europe 960619. Its
140-byte record keeps ten ranking rows and their native class, level,
name and completed-game fields. The score hook runs after the original
sorter has accepted a finalized player result.

## Mega Man 2 and Capcom Sports Club

The `megaman2` profile targets USA 960708. It keeps five time entries and
five score entries for each of the three routes, for 240 bytes. It saves
after the native sorter publishes a finalized qualifying entry.

The `csclub` profile targets Europe 971017. It keeps four five-entry
tables. Its 300-byte record includes the native ranking order and the
physical rows. The restore checks every table's pointer permutation
before it writes any ranking data to RAM.

## Generate and verify patches

Install GNU `m68k-linux-gnu-as`, `m68k-linux-gnu-ld`, `m68k-linux-gnu-nm`,
and `m68k-linux-gnu-objcopy` (Ubuntu package `binutils-m68k-linux-gnu`).

```sh
jtframe mra cps2 --patch --skipROM --skipPocket --setname ssf2t \
  --path /path/to/mame/roms
```

The `ROM.patch_sources` entry selects the alternate MRA and its source
directories. Each file in `profiles/` pins the program and key revision,
specifies hook addresses and labels, and gives the native EEPROM edits.
The common six EEPROM edits need only their addresses. JTFRAME derives the
stock program layout from the MAME database and verifies the local ZIP
members and the original instructions at each edit site.

The generator writes encrypted hooks and settings edits to
`patches/<set>.toml` and the unpadded score routine to
`scorecode/<set>.bin`. Version both together with the assembly sources.
Ordinary MRA generation checks that the binary matches the patches and
that they target the selected ROM revision. Keep local ROM archives, full
ROM images and original instruction data outside the repository.

The S-box tables originate from MAME `mame0264` `src/mame/capcom/cps2crypt.cpp`.
Attribution and the BSD-3-Clause notice are included with the Go package.
