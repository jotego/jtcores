Parses the core's mame2mra.toml file to generate MRA files.

The core folder must contain both cfg/macros.def and cfg/mame2mra.toml. The
machine data come from `$JTROOT/doc/mame.xml`.

With `--reduce`, the argument is the path to a full MAME XML file. The command
collects the `[parse].sourcefile` entries of every core in `$JTROOT/cores` and
writes the matching machines to standard output. Use it to refresh
`$JTROOT/doc/mame.xml` each time a core is added:

```
jtframe mra --reduce full-mame.xml > $JTROOT/doc/mame.xml
```

If `$JTROOT/doc/custom.xml` exists, it is parsed after `mame.xml` and merged
into the machine list. Entries with the same machine name override the one
coming from `mame.xml`.

Each repository is meant to have a reduced mame.xml file in $JTROOT/doc as
part of the source file committed in git.

The output will either be created in $JTROOT/release or in $JTBIN
depending on the --git argument.

Macros in macros.def are parsed by the MRA flow before conversion: MRA files
use the macros of the `mister` target and Pocket files those of the `pocket`
target.

From `$JTROOT/cores`, run `jtframe mra --skipROM *` to audit all cores after
updating MAME XML. The command validates ROM region names and builds and checks each set's MRA ROM layout, without opening ROM ZIP files or writing `.rom` files. It continues after TOML, region-name and ROM-layout errors and exits nonzero if any core or set fails. Errors identify the core and, for layout errors, the set.

ROM-less cores may provide a `cfg/mame2mra.toml` with no `[parse].sourcefile`,
no explicit `[parse].machine`, and no `[ROM].regions`. In that case `jtframe
mra` emits a dull MRA containing only the core metadata and RBF link, without a
ROM download node. This is intended for test cores whose required contents are
synthesized into FPGA BRAM.

Interlaced analog MRA variants are configured through `[video].interleaved_MRAs`.
See [core_mod bit 18](core_mod.md#interlaced-analog-video) for the byte encoding
and an example of the two generated NARC MRAs.

`jtframe mra` generates a separate MRA for each `altversion` of the selected
sets. Patches with the same `altversion` are grouped into one MRA under
`mra/_alternatives`. The title, filename and output set name include the
version. The source ROM ZIP names stay the same.
The ROM and checksum options also apply to these variants.
Regular sets exclude patches tagged with an `altversion`. Pocket lists these
variants under `_alternatives` and loads each variant's own patched `.rom`.

In `ROM.patches`, write `??` for one byte to leave in place. For example,
`data = "12 34 ?? ?? AB CD"` emits two MRA patches at the given offset
and four bytes later. Each `??` advances the offset by one byte.

Use `[[ROM.patch_sources]]` to include generated per-set TOML patches in the
regular MRA flow. The `patches` directory is relative to `mame2mra.toml`, and
each generated file has one `[[ROM.patches]]` entry for the set and version.
Its `hunks` array lists replacement data in offset order. Offsets are byte
addresses within the program ROM, and ranges must not overlap.

```toml
[[ROM.patches]]
setname = "example"
altversion = "Alternate"
hunks = [
    { offset = 0x120, data = "12 34 ?? ?? AB CD" },
    { offset = 0x200, data = "4E 75" },
]
```

JTFRAME also reads older generated manifests with one `offset` and `data`
pair per entry. The `binaries` directory
provides the matching per-set `.bin`, which is emitted inline as the optional
ROM `region`. `nvramsize` extends the stock inline NVRAM defaults with
zeros. Set `mister_only` to omit the Pocket variant and exclude the MRA
from MiST and SiDi conversion in `jtbin2sd`.
With `format = "m68k"`, the assembly is inserted into the program ROM.
Omit `altversion` to apply the generated patch to the regular MRA and any
alternate MRAs for each matching set.

Use `jtframe mra --patch <core>` to regenerate the TOMLs and binaries. Both
formats take `profiles` and `assembly` directories relative to `mame2mra.toml`,
validate the matching MAME ZIPs from `--path` and require
`binutils-m68k-linux-gnu`. ZIPs are still required with `--patch
--skipROM` because `--skipROM` controls full ROM output. Version the generated
TOMLs and binaries so ordinary MRA builds can run without the ZIPs or assembler.
If a generated asset fails validation, JTFRAME removes earlier MRAs for that
variant and exits with an error after writing the stock MRAs and valid
alternatives.

TOML elements (the Go types are in `src/jtframe/mra/types.go`). Keys are case
insensitive. Keys that match no field are errors, so a typo or an obsolete key
stops the parsing.

```
[global]
author=[ "name"... ]
webpage="..."
twitter="..."
platform="jtcore" # Pocket platform name, jt<core> by default
zip.alt="extra.zip|other.zip" # more ZIP names appended to each ROM node's zip list
Orientation={ Fixed=true } # use when rotation CW/CCW information from MAME is not reliable
# overrides MAME XML values. Only rotate is supported
overrule=[ { machine="...", setname="...", rotate=90 }, ... ]

[parse]
# each entry is a regular expression that must match the whole file name
sourcefile=[ "mamefile1.cpp", "mamefile2.cpp"... ]
# Explicit parent sets to keep clone families together when the parent
# is not part of the selected sourcefile list. The description is used
# to name alternate folders.
parents=[
    { name="parentset", description="Parent Description" }
]
skip.Setnames=["willskip1","willskip2"] # also machine, machines, setname
skip.Bootlegs=true # to skip bootlegs
skip.Descriptions=["Prototype"] # skip machines whose description contains a string
# replace MAME's description in the MRA name
rename=[ { setname="...", name="..." }, ... ]
debug={ # do not parse when --nodbg is set
	machines=[ "1942", "1943" ]
	setnames=[ "gng" ]
}
mustbe.devices=[ "i8751"... ]
mustbe.machines=[ "machine name"... ]
# Promote an alternative set as the main one
# use when the main set doesn't work
main_setnames=[ "setname"... ]

[video]
# Also generate "Game (15kHz) (...)" MRAs beside matching regular MRAs.
# Requires JTFRAME_CRT480I in macros.def. Normal MRAs and Pocket output
# retain native video; both MRA versions use the same RBF and game ROMs.
# Supports machine/machines/setname/setnames; omit to disable extra MRAs.
interleaved_MRAs = { machine="narc" }

[Pocket]
display_modes=[ 0x61 ] # add extra display modes for Analogue Pocket

[audio]
# volume byte of the download header, from 0x10 to 0xFF. 0x80 is unity gain, the default
volume=[ { machine="...", value=0x80 }, ... ]

[cheat]
# Cheat file, read from cores/core/cheat. The default is <core>.s
files=[
	{ asmfile="sameforall.s" }, # use the same file for all games
	{ machine="baddudes", setname="", asmfile="hbarrel.s", skip=false },
]

[dipsw]
# DIP bit count used to write the default value string, one byte per 8 bits.
# A DIP bit above it raises the count
bitcnt=16
rename=[ {name="Bonus Life", to="Bonus", values=[ "value1", "value2"...] }, ... ]
delete=[ { machine="..." names=[ "Name*", "match??" ] }, ... ] # use */? for matching
# applies an offset to the bit position of MAME's DIP sw tag given by "name"
# The bit count for the given DIP tag will start at the given value
# Used in TMNT and RIDER cores
offset=[
	{ machine="", setname="", name="", value=0 },...
]
# Add more options. target="mister" limits an entry to MRA files and
# target="pocket" to Pocket files. Without target, it goes to both
extra=[
	{ machine="", setname="", name="", options="", bits="", target="" },...
]
# specify default values, useful when different settings
# affect common bits
defaults=[
	# byte by byte, from LSB to MSB, comma separated
	{ machine="", setname="", value="ff,ff" }
]

[header]
# Specify the length in macros.def: JTFRAME_HEADER=length. It is 8 by default.
# The last 4 bytes belong to JTFRAME: volume of the game and three zeroes.
# data, registers, PCBs and offset cannot use them
# The header signal will be high during the header length
# Read the header in Verilog with the module generated from registers, below.
# Do not decode prog_addr by hand
info="Describe the header"
fill=0xff
# this can be used in mem.yaml for audio gain selection. A machine gets the index of
# the entry that matches it best: setname or parent before clones. An empty entry {}
# matches every machine with the lowest priority. Without a match the byte is 0xFF
PCBs = [
    { machine=  "aliens"   },
    { machines=["crimfght","gbusters"] },
    { machine=  "thunderx" },
    { machine=  "scontra"  },
]
# explicit data assignment in the TOML
data = [
	{ pcb_id = true, offset=0 } # filled with the PCB array information, offset must match audio.pcb_offset in mem.yaml
	{ machine="...", setname="...", dev="...", offset=3, data="12 32 43 ..." },
	...
]
# automatic header module generation, see "Header registers"
registers = [
	{ name="scr2bpp",   pos="1[0]", values=[{machine="hopmappy", value=1}], desc="Scroll uses only 2 color planes" },
	{ name="sndext_en", pos="2[0]", values=[{machines=["genpeitd","rthunder","wndrmomo"], value=1}], desc="Additional board for PCM sound" },
]


# region offset table at "start" byte in the header. This will also enable
# the LUT parameters in jtframe_dwnld automatically
offset = { start=0, bits=8, reverse=true, regions=["maincpu","gfx1","extra"], optional=["extra"] }

# List generated regions in optional when only some variants supply them.
# Keep them last in both offset.regions and ROM.order. Absent entries use FFFF.
# Supplied data is written as an inline ROM part and padded to its ROM.regions
# len, when specified. The start must align with the offset table units.

# regions emitted right after the inline header bytes, before the region
# stream. They count as part of JTFRAME_HEADER, so the inline bytes are
# JTFRAME_HEADER minus the embedded length (an error if it is larger). The
# JTFRAME bytes go after the embedded regions. If the
# game lacks the region, the inline header fills JTFRAME_HEADER. Embedded
# regions cannot be in [ROM] order nor in the offset table, and the offset table
# is relative to the end of the header. The downloader sees them as header bytes.
embed = ["key"]

# if there are black bars on the side of the image
# because of black tiles rendered by the software in some games, but not all
# this can be removed by the framework. In some cases, the value will be taken
# from MAME correctly, but in others with asymmetrical bands, a compromise
# value must be set here.
# MAME may have wrong information too. The explicit definition here will
# override the calculation derived from MAME.
frames = [
    { width=8 },
]

[buttons]
core=4 # number of buttons, JTFRAME_BUTTONS by default
# Names stay in core input-bit order. Optional map assigns one physical
# gamepad button per name, using A/B/X/Y/L/R (default order: ABXYLR).
# A is the right face button, B bottom, X top, Y left; L/R are shoulders.
# Example: { names="Shoot left,Shoot centre,Shoot right", map="YXA" }
# This produces MRA defaults Y,X,A and Pocket keys pad_btn_y/x/a.
# Use - for an unused input, e.g. names="Left,-,Right", map="Y-A".
# Map length must equal the number of names (maximum six); keys cannot repeat.
# Name and map are selected together by machine/setname, including clones.
# Omitting map keeps the existing defaults. --buttons overrides names and
# resets the MRA mapping to the default order.
# The framework appends Start, Coin, Core credits, Test, Service after the
# gameplay buttons. Their default pad mapping is Start, Select, L2, R2, L3.
names=[
	{ setname="...", machine="...", names="shot,jump" }
]
dial = [
	{ machine="...", raw=true, reverse=true }, # Send dial raw signals (much slower pulses)
]

[ROM]
# these MAME ROM regions make up the .rom file (index 0 in MiSTer)
# only specify regions that need parameters
# name accepts glob patterns with * and ? to merge multiple MAME regions.
# This only applies to ROM.regions, and the pattern must match at least one region.
regions = [
	{ name=maincpu, machine=optional, start="MACRONAME_START", width=16, len=0x10000,
		reverse=true, no_offset=true, overrules=[ { names=["...","..."], reverse=false }, ... ] },
	# reverse_only=[16] applies reverse only to the listed ROM widths
	{ name==soundcpu, sequence=[2,1,0,0], no_offset=true } # inverts the order and repeats the first ROM
	# With rom_len set, sequence values >= file count select fixed-size chunks:
	# index + chunk*file_count selects chunk N of that file.
	{ name="maincpu", sequence=[0,1,8,9], rom_len=0x20000, no_offset=true }
	{ name="simm3.?", width=16, sequence=[0,1,2,3,4,5,6,7], no_offset=true } # merge matching MAME regions
	{ name=plds, skip=true },
	# Set mirror=true to duplicate the parts until the region is filled, instead of filling with FF
	{ name=gfx3, rename="obj", mirror=true },
	# Set rom_len when the PCB socket is for a larger ROM than the one used on some games.
	# duplicate files to match it. You may also need to set no_offset=true to avoid warnings
	{ name=gfx2, rom_len=0x20000 },
	{ name=proms, files=[ {name="myname", crc="12345678", size=0x200 }... ] }	# Replace mame.xml information with specific files
	# sort_even=true puts the even files first, then the odd ones
	# singleton=true merges each file with itself (upper and lower halves interleaved)
	# frac={ bytes=1, parts=4 } interleaves groups of parts files. Each file gives
	# bytes bytes to an output word of parts/bytes bytes, which must be even
	# parts lists the files explicitly. map is the MRA map attribute of each part.
	# width must be the map length times 8
	{ name="maincpu", machine="...", width=16, parts=[
		{ name="a.040", crc="59bad625", length=0x40000, map="10" },
		{ name="b.020", crc="6add61ed", length=0x40000, map="01" },
		{ name="a.040", crc="59bad625", offset=0x40000, length=0x40000, map="10" },
		{ name="b.020", crc="6add61ed", length=0x40000, map="01" },
	] },
	# custom assembles cores/core/firmware/<setname or parent>.s for the given
	# device when there is no dump. i8751 uses as31, other devices asl
	{ name="mcu", custom={ dev="i8751" } },
	# regions called "nvram" are automatically skipped
]
# remove specific files from the dump
remove = [ "notwanted"... ]
# this is the order in the MRA file
order = [ "maincpu", "soundcpu", "gfx1", "gfx2" ]
# Default NVRAM contents, usually not needed
nvram = {
	machines=[ "supports nvram..." ] # NVRAM on all machines by default, clones included
	# if a file with the machine or setname and .nvm extension exists in the
	# cfg folder, its data will be set as the default NVRAM content
	# Each set takes the best matching entry, whatever the order: an exact
	# setname/setnames or a parent named in machine/machines beats a clone
	# falling back to its parent's machine/machines entry, which beats an
	# entry without selectors. Group sets sharing the same data in one entry
	defaults=[
		{ machine="...", setnames=["...","..."], data="00 22 33..." },...
	]
	# Every matching patch overwrites bytes of the chosen default. Use them
	# for clones that differ in a few bytes instead of repeating the data
	patches=[
		{ setnames=["...","..."], offset=0x13, data="01 02" },...
	]
	# if a ROM region with the name "nvram" exists, and no default data
	# was specified, it will be loaded here
	# The NVRAM size is the release value of JTFRAME_IOCTL_RD: jtframe mra
	# reads macros.def as a release build, so debug lines do not count.
	# Defaults longer than that size are truncated with a warning
}
# split ROM regions in two halves. Each ROM file is split in two
# and each half is merged independently
splits=[
	{ machine="...", offset=0x10000 },
	# if the region is not interleaved, an additional min_len
	# attribute can be set. See kchamp for an example
	{ machine="...", offset=0x10000, min_len=0x2000 },
	# region limits the split to one region. Without it, it applies to all
	{ machine="...", region="gfx1", offset=0x10000 },
]
# insert len bytes of FF in a region when its data reach the given offset
blanks=[
	{ machine="...", region="tiles1", offset=0x20000, len=0x20000 },
]
# Patch the final ROM file, the offset will be automatically adjusted
# to add JTFRAME_HEADER
patches = [
	{ machine="...", setname="...", offset=0x0000, data="01 02 03..." },...
]
# file extensions used for cartridge loading
carts=["rom","bin"]
# Pocket firmware file name, for consoles
firmware="bios.bin"
```

## Header registers

Each entry of `[header] registers` is a configuration value stored in the ROM
header. `jtframe mra` writes it in the MRA files and generates
`cores/<core>/hdl/jt<core>_header.v`, which reads it in the FPGA:

```
registers=[
    { name="game_id",   pos="0[1:0]", desc="0=1942, 1=Vulgus", values=[{ machine="vulgus", value=1 }] },
    { name="fd1094_en", pos="17[0]",  desc="FD1094 encryption", values=[{ dev="fd1094", value=1 }] },
    { name="pcbid",     pos="2[7:0]", desc="PCB id" },
]
```

- `pos` is `byte[msb:lsb]`. A comma-separated list joins several bytes, most
  significant first.
- `values` takes `machine`, `machines`, `setname`, `setnames` and `dev`. The
  best match wins and `value` is an integer, not a hexadecimal string. The
  register is 0 in the other sets.
- A register without `values` reads a byte written by `data`, such as `pcb_id`.
- It is an error for two registers to share a bit, for a register to be out of
  the header, or for a register with `values` to use a byte of `data` or of the
  `offset` table, which takes at least bytes 0 to 9.

Connect the module in the game file:

```Verilog
jt1942_header u_header(
    .clk       ( clk            ),
    .header    ( header         ),
    .prog_we   ( prog_we        ),
    .prog_addr ( prog_addr[7:0] ),
    .prog_data ( prog_data      ),
    .game_id   ( game_id        )
);
```

The address port is 8 bits wide in every core, but the module only compares the
bits that `JTFRAME_HEADER` needs, so the rest take no logic. If `mem.yaml` sets `game`, the module
takes the name of that game, as in `jtoutrun_header` for `shanon`, so the shared
game file works in both cores.

`jtcore` and `jtsim` create the file with `gen-header.sh` when it is missing or
older than `mame2mra.toml` or `mem.yaml`, and `jtframe files` adds it to the project. Do not
list it in `files.yaml` or commit it.

