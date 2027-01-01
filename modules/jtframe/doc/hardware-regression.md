# Hardware video regression

`jtutil regression` runs every game that has a CAB file on MiSTer boards and
compares the captured frames with the approved references. `jtutil mame-frames`
approves new captures that match MAME. A designer reviews the rest. Cores that
support it also record their audio during the same run (see
[Audio capture](#audio-capture)), and its per-frame checksums are compared too.

## Core support

The capture needs the `JTFRAME_REGRESSION` macro, which normal full-HDMI MiSTer
builds (`jtcore <core> -mr`) define by default. Builds without HDMI (`-mrq`,
`-qq`, credits mode, `MISTER_DEBUG_NOHDMI`) remove it; `-u JTFRAME_REGRESSION`
disables it explicitly. Under the project's macro-presence semantics a value of
`0` still enables it. Interlaced builds cannot capture; `JTFRAME_CRT480I`
builds capture the native picture, not the 480i one. Vertical games are captured unrotated, with
the Video Rotate option set to No.

A core with `JTFRAME_REGRESSION` must still play normally with a stock Main
that lacks the regression commands. Capture and CAB replay need the matching
Main build.

The checkpoint of a captured frame is in the range 1..32767: checkpoint N is
the frame that ends native interval N-1. A Main capture session has a 300-second
wall-clock deadline, so the checkpoint range does not allow a 32767-frame
session.

## Capture block

`jtframe_mister_capture` handles the CAP_* commands, derives the checkpoint
tags from the CAB replay counters and writes the frames. It runs entirely on
`clk_sys`, which is also `clk_rom` and `DDRAM_CLK`, so the only clock crossing
is Intel's f2sdram bridge and ordinary STA covers the capture logic. The HDMI
scaler (`ascal.vhd`) is the unmodified MiSTer version.

It captures the core's native video, the `arcade_video` output before the OSD
and the scaler. While a capture is armed, every native frame is packed as
RGB888, rows padded to a 256-byte pitch, and written through the core's DDR
port to a fixed 2 MB slot at HPS address `0x3FE00000`. Pixels start 256 bytes
into the slot. A frame starts at the first active pixel after the game's LVBL
falling edge; the same edge produces the checkpoint of the interval that just
ended. When the frame with the requested checkpoint has been written, writing
stops and the slot stays frozen while the game keeps running. The block waits
for its last burst to be accepted, then publishes the descriptor (READY).
Capture never pauses or slows the game. There is no hold watchdog: a frozen
slot blocks nothing, and Main enforces its own hold deadline.

The block takes the video DDR client from `screen_rotate` only while it has
data to write; capture requires rotation off, so `screen_rotate` is idle then.
A DDR ROM download (`ioctl_rom`) is an unsupported video mode, and the DDR
port only changes owner between bursts. Faults: bad length (1), bad word (2),
bad state (3), late target (4), lifecycle change (5), unsupported video mode
(6), tag sequence (7), write overrun (8), bad release (0x0C) and geometry
change (0x0E).

The native v3 capture path advertises capability bit 6 in CAP CAPS word 3.
Matching Main reads a 64-byte descriptor over UIO; its IEEE CRC protects the
descriptor. Mode bit 13 marks the core DDR slot (slot 0, 2 MB stride, base
`0x3FE00000`); Main builds that predate it reject the descriptor as an
unsupported mode. Bytes 36..39 hold the number of 256-byte slot blocks,
including the 256-byte offset before the pixels; bytes 40..43 contain the
algorithm tag `GFW1`; bytes 44..47 hold the write-side hash. Starting at zero,
for each little-endian 32-bit payload word (including row padding), GFW1
shifts the 32-bit state left, XORs `0x00400007` when the previous top bit was
set, and XORs the word. It detects reordered DDR payloads but does not
establish that the source game produced the correct frame or independently
detect every possible corruption.

The slot remains owned and protected while Main copies its pixels. READY means
the target writes were accepted by the DDR port; Main verifies the copied
payload against the checksum and retries a mismatch within the hold deadline.
It then checks a fresh CAPS response for the same owned, fault-free READY
result and freshness before releasing the slot. The v3 image receipt records
the descriptor, checksum, and READY and post-copy CAPS witnesses. Ordinary
gameplay with stock Main remains a requirement.

## Cores that use DDR for video

In cores with a `JTFRAME_LF_BUFFER` in DDR or `JTFRAME_MR_GAME_DDR` the game
needs the DDR port all the time. `jtframe_mister_ddrshare` lets the video and
audio writers in for one 32-beat burst at a time, only when:

- the game has no request, open burst or read data pending, and has been quiet
  for 8 cycles
- the start of the horizontal blank, when the line-frame buffer reads the next
  line, is over 128 cycles away in either direction

A game request that arrives during a capture burst waits for the rest of it, about
40 cycles. The line-frame buffer reads are never delayed, and its writes keep
enough margin with the usual DDR waits. If the writers do not find enough gaps,
their FIFO overruns and the capture fails. The rules are proven in
`target/mister/ver/ddrshare_formal`.

The delay of the DDR changes in each run, because the core shares it with Linux.
Without more care that delay reaches the game: the line-frame buffer starts the
next line later, the objects move their SDRAM requests, and those delay the CPUs
and the sound. `ddr_steady` hides it while a CAB is loaded:

- `jtframe_lfbuf_ddr` waits a fixed number of cycles before it starts the next
  line, enough for the usual DDR delays
- `jtframe_mister_ddrsteady` gives the data of each `JTFRAME_MR_GAME_DDR` read
  after 192 cycles

A longer DDR delay is not hidden, and the frames may then differ from the
reference. The game runs slower with the fixed delays, so they are off in normal
play and the timing is not the same as in the regression.

## Audio capture

`jtframe_mister_audcap` records the core's audio mix while a regression runs.
It is part of every build with the capture block, runs on `clk_sys` like it,
and never pauses or slows the game.

It records `snd_lin`/`snd_rin`, the core's mix before the MiSTer audio filters.
The core's mixer has already applied `snd_vol`, the OSD volume (0x80 after
reset) times the volume in the
ROM header. It takes one sample at each rising edge of
`snd_sample` (192 kHz for cores with audio channels in `mem.yaml`). That is
the signal the simulator writes to `sound.raw`. Each sample is one 64-bit
little-endian record:

| Bits | Content |
| --- | --- |
| 63..48 | left |
| 47..32 | right |
| 31..17 | tag: 0 before the CAB replay starts; N during interval N-1, so tag N belongs with checkpoint N; M+1 once a replay of M intervals ends |
| 16 | 1 |
| 15..0 | sequence number, 0 at start, wraps |

Records go to a ring buffer of 2^20 records (8 MB, about 5 s at 192 kHz) at
HPS address `0x3F000000`, in 32-record (256-byte) bursts. The audio and video
writers share the core's video DDR client. Ownership changes only between
bursts, alternating when both have data. A 128-record FIFO covers the time the
other writer holds the port. Like video capture, recording requires
untransformed video (`video_ok`). Losing it during a recording sets the fault
flag and stops recording.

Commands on the capture UIO range:

| Opcode | Transfer | Meaning |
| --- | --- | --- |
| `0x93 AUD_CTRL` | write one byte | bit 0 set: start, accepted only when idle; it clears the flags, sequence number and record count, and restarts at the ring base. Bit 0 clear: stop. |
| `0x95 AUD_STATUS` | read 8 words, optionally 10 | see below |

| Word | Content |
| --- | --- |
| 0 | `0xA0D1` |
| 1 | version 1 in the high byte; log2 of the ring size in records in the low byte |
| 2 | bit 0 running, bit 1 FIFO overrun, bit 2 fault, bit 3 idle, bit 4 peak counter available |
| 3 | ring base address bits 31..16 |
| 4, 5 | records written since start, low word first: always whole bursts |
| 6, 7 | `clk_sys` cycles per 1,024 samples, low word first |
| 8, 9 | when word 2 bit 4 is set, replay sample intervals with `snd_peak`, low word first |

CAP CAPS word 4 bit 0 advertises audio capture.

The reader keeps its own record count. New records are those between it and
word 4-5, at ring index count mod 2^20. If the count is more than one ring
ahead of the reader, the reader has lost records. A FIFO overrun drops samples
but keeps counting them, so it shows as a jump in the sequence number. After
a stop the block pads with zero records to a whole burst, writes it, and then
reports idle; zero records are padding.

Main starts the recording after arming the CAB replay. When the replay ends,
it stops the recording once it has copied a record of tag M+1, so frame M has a
fixed end. It copies the new records at each poll into
`/tmp/jtcap/<setname>/audio.pcm` (16-bit stereo, left first) and lists in
`audio.idx` the first sample of each tag, ending with
`end <samples> <cycles per 1024 samples>`. A sequence gap, an overrun or a
fault ends the session with an error.

Bit-exact audio across loads needs every clock enable of the sound path to
restart when the game leaves reset, since the time from FPGA configuration to
that moment changes on each load. `jtframe_gated_cen` (the `mem.yaml` clocks)
already did. `jtframe_frac_cen` restarts its counters on the falling edge of
its `rst` input; the 192 kHz sample strobe of `jtframe_rcmix` and
`game_audio.v` connects it to the game reset. Cores whose own
`jtframe_frac_cen` instances drive sound tie `rst` low and may need it
connected if their audio does not repeat.


## Games and CAB files

A game takes part when `cores/<core>/ver/<setname>/reg.cab` exists.
`modules/jtframe/devops/reg-cabs.sh` copies those files to `release/cab/<setname>.cab`;
compile-all runs it, so its zip carries them. Only main sets can have one: the
regression reads the MRA files at the top of `release/mra`, and `jtframe mra`
puts the other sets in `_alternatives`. A main set has no `cloneof` in
`doc/mame.xml` or is listed in `main_setnames` of `mame2mra.toml`.
`reg-cabs.sh --check` fails on any other set, and the `framework` pull-request
check runs it on Gitea and GitHub. The CAB grammar is that of
`jtsim` (see `modules/jtframe/verilator/cabinet.cpp`); the Go reader in
`regression/cab.go` shares its golden vectors. A regression CAB starts with
`capture N` and the hardware captures frames N, N+100, ... up to the last CAB
line, which must be below 32768. The frame files are `frame_%08d.png`, numbered
by CAB line.

## Running

```sh
jtutil regression --commit <hash>   # $JOTEGO/core-builds/<short hash>.zip
jtutil regression --poll            # newest successful compile-all build
jtutil regression --core <core,...> # cores from the working tree
jtutil regression --busy            # is a regression running?
```

A regression only needs the MiSTer files. `gh workflow run compile-all.yaml -R jotego/jtcores -f targets=mister`
builds just those, which is quicker than a full compile-all. Its zip has the same name and lacks the other platforms.

The same run keeps the Quartus reports in one GitHub artifact per target: `<short hash>-reports-mister`, `-pocket`,
`-mist`, `-sidi` and `-sidi128`. `$JTFRAME/devops/save-reports.sh` selects them. `<core>/` holds the map, fit and timing
reports and summaries of the published RBF, or `<core>/failed-<seed>/` those of every seed when none was published. A
seed with negative slack also has its worst paths in `*.timing.rpt`. They are not copied to `$JOTEGO/core-builds`. To
read them:

```sh
gh run download <run id> -R jotego/jtcores -n <short hash>-reports-<target> -D <empty folder>
```

`flow.rpt` is left out because it lists the macros, and with them the beta key. The script compares the others with
`$JTUTIL/beta.bin` and looks for access tokens. When one of them may show a secret, or there is no key to compare with,
it saves no report of that core and target.

`--commit` takes any commit name that git resolves and unpacks `release/mister`,
`release/cab` and the top-level MRA files of the compile-all zip named after
its 7-character short hash. `--poll` asks `gh` for the latest successful
compile-all runs and takes the newest one. It stops when that commit was
already tested, downloads the zip when it is missing and goes on to the next
older run only when the local checkout does not know the commit or the zip
cannot be had. It does nothing when another
regression holds the lock. `--core` takes a comma-separated list of cores and
builds one release folder from the working tree: the RBFs from
`$JTROOT/release/mister` (build them with `jtcore <core> -mr`), the MRA files from
`jtframe mra` and the `reg.cab` files of the cores. The games of all the cores
share one board queue, so testing several cores at once keeps every board busy. It needs `JTUTIL` set to the
folder that holds `beta.bin`, so that beta MRA files load. A dirty tree is
allowed and is marked as such.

A running regression holds an exclusive `flock` on `$JOTEGO/regression/log/lock`;
the file stays when it ends. `--busy` (`-b`) checks that lock without waiting
and without a board: it prints `regression in progress` and exits with 0, or
prints `no regression in progress` and exits with 1. It takes a shared lock for
an instant, so a regression that starts at that moment would find the lock
taken (`--poll` then skips that round).

The release folder goes to `/media/fat/_<short hash>` of each board with `jtbin2mr`.
That needs `MISTERPASSWD` and wipes the core settings of the board; a board
whose copy takes over 10 minutes is left out. The boards are given by
`--boards`, or else by `boards` in the lab file (see below); with neither the
run stops. They share one SSH connection each. Every board takes the next game from a shared
queue:

1. check SSH, Main and its FIFO `/dev/MiSTer_cmd`
2. clear `/tmp/jtcap` and `/tmp/MiSTer.log` and send `load_core <mra>`
3. wait for the state `loaded` in `/tmp/jtcap/status.json`, at most
   `--load-limit` (30 s)
4. send `cab_session_start <setname> <cab>` and wait for `done`, at most
   1.2*(M+1)/50 seconds for a CAB whose last line is M (50 Hz is the lowest
   refresh rate of the cores)
5. check that the status is protocol 3 for this game, fetch
   `/tmp/jtcap/<setname>/*.png` and check that every capture frame is there
6. when the core recorded audio, fetch `audio.pcm`, `audio.idx` and the optional `audio.peak` and
   reduce them to `audio.crc` and `audio.flac` (see below)

An operational error is retried once, preferably on another board, and is then
recorded as ERROR with the Main logs. The board reboots after each error and
leaves the run if it does not come back. Frame mismatches are not retried.

### Lab file

Values specific to one lab live in `$JOTEGO/regression.yaml`, never in the
repository. A missing file, or a missing key, takes the default:

| Key          | Default                      | Use                                                   |
|--------------|------------------------------|-------------------------------------------------------|
| `boards`     | none: the run stops          | MiSTer host names, unless `--boards` gives them       |
| `ssh_user`   | `root`                       | SSH login on the boards                               |
| `mame_path`  | none: no mount check         | Network ROM mount that must be up after a reboot      |
| `repository` | `gh repo set-default --view` | GitHub owner/name for `--poll` and GitHub reports     |
| `workflow`   | `compile-all.yaml`           | GitHub workflow whose builds `--poll` takes           |

```yaml
boards: [board1.local, board2.local]
ssh_user: root
mame_path: /media/fat/<network-mount>/games/mame
repository: owner/jtcores
workflow: compile-all.yaml
```

Unknown keys are an error. The repository is resolved before the run starts,
and only when the run reaches GitHub: `--poll`, or a full run with
`--publish-to github`.

## Results

Each game has a folder `$JOTEGO/regression/<core>/<setname>/`:

| Folder | Content |
|---|---|
| `ref/` | approved reference frames |
| `new/` | captured frames of a game without `ref/` |
| `fail/` | captured frames that differ from `ref/`, with `MiSTer.log` |
| `error/` | Main logs of the failed attempts |
| `rejected/` | frames rejected in review |
| `log` | one row per result or review action |

Audio is kept as two files in the same folders:

| File | Content |
|---|---|
| `audio.crc` | the loudness, then one line per frame 1..M: frame, samples and the CRC32 of its 16-bit stereo samples at 192 kHz |
| `audio.flac` | the audio of frames 1..M resampled to 48 kHz, to listen to in review |

The raw 192 kHz capture is deleted. Audio is compared over the same frames as
the video, from the first capture frame to M; a frame differs when its sample
count or its CRC differs. Audio mismatches make the game fail, and the message
gives their count (`audio 12/3501 frames differ`). When the frames match `ref/`
but `ref/` has no audio yet, the audio is added to `ref/`, the game passes with
`audio adopted` and its `log` gets an `AUDIO` row. A capture without audio is a
failure when `ref/` has audio. A core whose audio is not repeatable fails on
the next run; its sound clock enables must then restart with the reset (see
[Audio capture](#audio-capture)). The review page plays both FLAC files of a
failed game and shows a table of their loudness, peak and audible share, with
the change in dB; a loudness change over 0.5 dB is shown in red. References
from before the loudness line in `audio.crc` are measured from `audio.flac`.

A capture that shows too little of the game proves nothing, so the whole game
fails and its capture goes to `fail/` for review, whether or not `ref/` exists:

- **Blank video:** a frame is blank when fewer than 1% of its pixels differ from
  its most common colour. More than half of the frames blank gives
  `video mostly blank, 30/40 frames blank`.
- **Silent audio:** loudness is measured as in ITU-R BS.1770-4 over the compared
  frames: K-weighted power in 400 ms blocks taken every 100 ms, where a block
  above -70 LUFS is audible. Fewer than 10% of the blocks audible gives
  `audio too silent, 4% audible`. A core that records no samples has no audio
  and is not rejected.

A rejected capture is never adopted into `ref/`, and the review page gives the
reason. Most games stay silent in attract mode until a coin is inserted, so the
fix is to insert a coin and start a game in the CAB. The first comment line of
`audio.crc` gives the audible share and the integrated loudness: the mean power
of the audible blocks within 10 LU of their average, so silent stretches do not
lower it. It is measured after the per-game volume of the ROM header.

### Audio levels

The loudness of each game with audio goes into the progress file, with its
sample peak and the header volume of its MRA (0x80 is unity, see `doc/sdram.md`).
The loudness is the level heard; the advice removes the gain of the current
volume before suggesting a new one. LUFS (Loudness
Units relative to Full Scale) count in dB; a full-scale sine in both channels
reads 0 LUFS. The target is -23 LUFS, the EBU R128 broadcast level.

When games play more than 2 LU from the target, the report of the run (the
Gitea issue or GitHub summary) adds an `Audio levels` section. For each game
it gives the loudness, peak, current volume, suggested volume
and the level that it reaches, followed by `{ setname=..., value=... }` entries
for each core's `[Audio] volume` list in `cfg/mame2mra.toml`. The suggestion
stays within 0x10..0xFF and never lifts the sample peak above 0 dBFS. When that
cannot reach the target, the section says so: `raise the core gain 4.5 dB`
means the gain in the `audio` section of the core's `cfg/mem.yaml` must change first, and
`peaks limit the gain` means that the game cannot get louder without clipping.
Each mixer channel saturates before the volume is applied, so a higher core gain
must leave every game of the core below 0 dBFS at the mixer: the peak minus the
gain of its volume. Quieter games beyond that need gain selected per game.

### Mixer saturation

During the CAB replay the capture block counts sample intervals in which
`snd_peak` was asserted, once per interval even if several channels clipped.
The count starts at zero on AUD_CTRL start. It excludes the pre-roll and
post-roll and includes frames before the first video checkpoint. A channel,
the sum or the final multiplier can saturate even when filtering leaves
the recorded peak well below 0 dBFS.

After draining the FIFO, Main reads the two extra status words when available
and writes the decimal count to `audio.peak`. Older readers can still read
eight words. With an older Main or RBF the file is absent and the review
table shows a dash. The review pages give the count as time, at 192,000 samples
per second: 49,484 samples are 257.7 ms. `none` means that the counter was
present and saw no peaks.

`jtutil regression` stores the count in the `# snd_peak` header of `audio.crc`
and in the progress JSON under `snd_peak`. A nonzero count triggers a
warning in the summary and suppresses automatic volume suggestions for
that game. The count does not affect PCM checksums or the pass verdict.

When the saturation of a game is acceptable, list it in
`cores/<core>/cfg/reg.yaml`:

```yaml
exceptions:
  - setname: bloxeed
    snd_peak: 1000
    reason: The game over effect is much louder than the music
```

The three keys are required, and `reason` is one line without `|`. `snd_peak` is the largest accepted count. Up to
it, the summary lists the game as accepted with its reason, the review page
does not mark it as `saturation`, its volume is checked as usual and the Gitea
report can close. A higher count is reported like in any other game. Full runs
read the file from the commit of the build and `--core` runs from the working
tree. The exception is saved with the result in the progress JSON, so a later
edit does not change earlier runs.

### Start-up pops

Games are silent right after reset, so sound in the first 100 ms of the capture
is a pop, often a step in the DC level of the sound output. `audio.crc` keeps
the largest sample magnitude of those 100 ms in a `# start-up peak` line. A
peak above -40 dBFS goes into the progress file, and the report adds a
`Start-up pops` section listing those games with their peak. A pop does not
fail the game.

A capture identical to `ref/` clears `new/`, `fail/`, `error/` and `rejected/`.
Any other result replaces its own folder and removes the others, except that an
error keeps `new/`, `fail/` and `rejected/`. `ref/` is changed only by the
review commands, by `mame-frames` and by audio adoption.

Several accounts can share the results: `jtutil regression` and `jtutil
mame-frames` write them with permissions for the owner and the group only, and
the group can change them. To keep the same group in everything they create, set
it once on the storage, with the setgid bit on its folders. Run these commands
as the owner of the files while no regression is running:

```sh
chgrp -R <group> "$JOTEGO/regression"
chmod -R u+rwX,g+rwX,o= "$JOTEGO/regression"
find "$JOTEGO/regression" -type d -exec chmod g+s {} +
```

A `log` row has the time, who wrote it (the short commit, `manual` or `mame`),
the verdict and the CRC32 of `ref/`, or `--------` when there is none:

```
2026-11-23 14:01:07 ea28925       NEW         --------
2026-11-24 08:48:51 manual        ACCEPT      a35cb818
```

Each run keeps its progress in `$JOTEGO/regression/log/<short commit>.json`
and a text log beside it; a `--core` run uses `manual-<short commit>[-dirty]`
so it never marks a commit as tested. Running the same commit again resumes it;
`--commit` also reruns its ERROR games and `--core` reruns everything.
`log/lock` is the flock that keeps one regression, review or `mame-frames`
promotion at a time.

A full run publishes a summary with `--publish-to`: `github` (an issue in
jotego/jtcores, through `gh`), `gitea` (an issue in `GITEA_REPOSITORY` at
`GITEA_SERVER_URL`, with `GITEA_TOKEN`; the repository must be private) or
`none`. `--core` runs publish nothing.

Gitea reports get the `regression` label, which is created when the repository
does not have it. The issue is closed when every game passes with the right
volume. It stays open when there are new, failed or errored games, games in the
`Audio levels` section or games that saturate the mixer without an exception in
`cfg/reg.yaml`. Start-up pops do not
keep it open.

## Review commands

```sh
jtutil regression --review
jtutil regression --accept splatter
jtutil regression --accept cps1,cps2
jtutil regression --unaccept bodyslam
jtutil regression --reject splatter
```

They take a setname or a core; a core acts on all of its pending games. They
take the shared `log/lock` and fail while a regression runs. Each appends a
`manual` row to the game's `log`.

`--accept` makes the pending `new/` or `fail/` frames `ref/`, replacing the old
reference, and logs ACCEPT with the CRC of the new `ref/`.

`--unaccept` turns `ref/` back into `new/` and logs UNACCEPT with `--------`.
It refuses a game that already has `new/` or `fail/` frames.

`--reject` moves `new/` or `fail/` to `rejected/`, replacing an older
`rejected/`, and logs REJECT with the CRC of `ref/`. The next capture of the
game removes `rejected/` unless it ends in an error.

`--review[=address]` serves web pages, at `localhost:8090` by default; use
`--review=:8090` to reach them from other computers. The first page counts the
games of each core that are in `new`, `fail`, `error`, `rejected` or `ref`, and
those with audio problems:

- `volume`: more than 2 LU away from the loudness target
- `saturation`: the mixer clips, and the column gives for how long in total
  during the replay. Their volume is not checked. Games within the limit of
  their `cfg/reg.yaml` exception are not included
- `pop`: sound in the first 100 ms after reset

The audio data comes from the latest run in `log/` that measured each game, so
it is there for the games that pass too. The buttons at the top choose which
games to see, and several can be on at once. `to review` and `audio problems`
select a group. The page then lists those games with their levels, the volume
advice and links to their captures. The selection is in the address, such as
`/?show=volume&show=saturation`, so it can be bookmarked. The numbers in the
table open the list for that core.

A core page shows every pending game of the core in one page, with all its frames. A `fail` frame
that differs from `ref` shows the reference, the capture and a picture with the
differing pixels in red. Each game has its own accept and reject buttons and an
exclude box, unticked at first. The button at the bottom accepts every game
that is not excluded. When no pending game is left in the core, the page moves
to the next core with pending games, or to the first page after the last one.
Error games list their Main logs, and rejected games their names.

The `play` button of each game shows its frames as an animation in step with the
music of `audio.flac`: each frame appears at its time in the audio, and both end
together. The audio controls and the slider move the two of them. For a `fail`
game with differing frames, the reference is on the left and the capture on the
right; the button plays the audio of the capture, and the controls of the `ref`
audio also move the animation. A game without audio plays at 1.2 frames per
second. The references page has the same player.

The references page of a core, linked from the first page and the core page,
shows the `ref/` frames and audio of each game. Its level table has a second row
with the latest run that measured the game, because older references have no
saturation count. Rejecting a reference moves
`ref/` to `rejected/`, replacing an older `rejected/`, and logs REJECT-REF with
`--------`, so the next capture of the game is `new`. A game with `new/` or
`fail/` frames must be reviewed first.

## MAME frame validation

```sh
jtutil mame-frames [--core <core>] [--setname a,b] [--dryrun] [--jobs 4] \
  [--mame mame] [--rompath ~/.mame/roms]
```

`mame-frames` checks every game that has `new/` and no `ref/`, optionally only
those of one core or some setnames. It compares the frames only: `audio.crc`
and `audio.flac` are not checked, and a match promotes them with the frames.
For each game it:

1. copies `new/` to a work folder under `/tmp`
2. refuses frames that are all black or all identical
3. reads `cores/<core>/ver/<setname>/reg.cab` as it was in the commit that
   captured `new/`, the one in the last NEW row of the game's `log`, with
   `git show` in `$JTROOT`. When git does not have that commit, or the run was
   dirty, it uses the working tree file and says so
4. runs MAME off-screen (`-video none`, `SDL_VIDEODRIVER=dummy`) with every
   setting directory inside the work folder and `XDG_CONFIG_HOME` pointed
   there, so the user's MAME setup is not used
5. seeds MAME's NVRAM with the defaults of the game: `cfg/<setname>.nvm` (or
   that of its parent), the NVRAM defaults or NVRAM region of
   `cfg/mame2mra.toml`, or the index-2 data of the generated MRA in
   `$JTROOT/release/mra`. Declared defaults must agree with the generated MRA
   and `rom/<SETNAME>.RAM` when those exist
6. replays the CAB inputs, one CAB line per MAME frame, and saves every frame
   up to 500 frames past the last captured one. The emulated time, which also
   skips MAME's startup screens, may not exceed 299 seconds; the wall-clock
   limit is that time plus 10%, at most five minutes
7. matches each captured frame, in order, with the first MAME frame after the
   previous match that is equal once the colour channels are cut to the bits
   that the MiSTer video keeps. `arcade_video` passes only the top 4 bits of
   each channel unless the video is 24-bit, and `jtframe_mister` sends
   `JTFRAME_COLORW` 5 and 8 as 24-bit video. So COLORW 5 and 8 compare at 5 and
   8 bits and any other width at COLORW bits, at most 4. COLORW comes from the
   core's MiSTer macros, parsed in a separate `jtutil` process, so a broken
   core only fails its own games

The CAB input bits map to MAME's COIN, SERVICE1, START, P1/P2 joystick and
button 1-3 tokens. `test`, `reset`, `dipsw=`, `cheat=` and `dump` cannot be
replayed and fail the game. When a frame does not match, the output says whether
it only differs in its outer pixel border.

A match is PASS: `new/` becomes `ref/`, as with `--accept`, and the game's log
gets an ACCEPT row by `mame`. The promotion takes `log/lock` and checks that
`ref/` is still absent and that `new/` did not change during the comparison.
While a regression run holds the lock, a match is reported as BUSY and the game
is left as it is. A mismatch is FAIL and changes nothing. `--dryrun` compares
and promotes nothing. The output has one line per game and a final count.

## Gitea workflow

`.gitea/workflows/hardware-regression.yaml` runs `jtutil regression --poll
--publish-to gitea` on the `regression-host` runner. It is started by hand for
now. It checks `log/lock` first and skips the run when a regression is going
on, clones master without submodules into a temporary folder, sources
`setprj.sh` and runs `modules/jtframe/bin/regression-action.sh`, which builds
`jtutil` and runs it in the background so that a cancellation reaches it.

The `JOTEGO` repository secret names the private storage. The runner account
needs `MISTERPASSWD` for `jtbin2mr`, SSH access to the boards and its own `gh`
login for the compile-all builds; the Gitea token comes from the job. The job
output stays short: the `jtutil` output goes to
`~/.local/state/jtcores-regression/action-<run>-<attempt>.log` on the runner.
