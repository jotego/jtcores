# JT680x MC68x0x Compatible Modules

By Jose Tejada (@topapate)

## MC6802 core

Use `cfg/jt6802.yaml` and instantiate `jt6802`. The wrapper sets the
`M6802` parameter on its own `jt680x` instance. The default `jt680x` still
uses the 6801/6301 controller. The 6802 configuration generates both
`6801.uc` and `6802.uc`, so a 6801 and a 6802 can share a design. `jt6802_ucode`
decodes CPX and the extra addressing modes from the generated 6802
constants. Elaboration fails if shared ALU or register selector encodings
differ between the generated 6801 and 6802 headers.

`cen` is four times the nominal E clock. `ready` is active high and `mr_n` is
active low; either can hold a high-E transfer. `enable` pauses the external
phase clock. `done` marks one accepted transfer, and `opcode_fetch` marks an
accepted opcode read. `rst` resets the bus phase; `cpu_rst` resets and
resynchronizes the CPU without resetting the external phase. The CPU wrapper
does not include the on-chip 128-byte RAM or RE/ROM mapping: the containing
core owns those parts of the address map and memory interface.

The native profile implements the documented MC6800 instruction set. Behavior
for other opcode bytes is unspecified. With `EXT_DECODE=1`, the caller supplies
the decoded opcode on `opcode`; `opcode_raw` exposes the byte read from memory.

## NSC8105 core

Use `cfg/jtnsc8105.yaml` and instantiate `jtnsc8105`. With `m6802` low the
wrapper swaps opcode bits 6 and 7, and bits 0 and 1. Operand bytes pass
through unchanged. The wrapper feeds the decoded opcode to `jt6802` with
`EXT_DECODE=1`.

Seicro sets `m6802` high for `sectrzont` and `friskytb` to use native
MC6802 opcode order. Both modes share one CPU and one microcode ROM.
The NSC8105 profile includes the MC6802 instructions and adds BRN,
direct JSR, STIM, BTST and the two ADDX forms. Select one configuration
per build as both generate `6802.uc`.

### Resource usage

Processor | Module | 4-input LUTs | Flip-flops | M9K blocks
----------|--------|-------------:|-----------:|----------:
MC6802    | `jt6802`    | 1823 | 212 | 0
NSC8105   | `jtnsc8105` | 1942 | 212 | 0

Standalone Yosys 0.72 synthesis with `synth_intel -family cycloneive`
mapped each 8192 × 42 asynchronous microcode ROM to logic. The counts
come from `cycloneive_lcell_comb` and `dffeas` before placement and
packing. The NSC8105 count includes the mode input. Both exclude board RAM.

### Verification

Seicro ties `irq` and `nmi` low. IRQ and NMI entry, WAI wake-up and RTI
are exercised by the wrapper unit tests. The decode test runs a 6801 and
a 6802 concurrently and checks their different CPX flags.

```sh
source setprj.sh
jtframe ucode jt680x 6801
jtframe ucode jt680x 6802 --report
jtframe ucode jt680x nsc8105 -o 6802 --report
"$JTFRAME/bin/simunit-all.sh" --only jt6802,jtnsc8105 --jobs 1
```

The opcode simunit checks all 197 documented opcodes against an independent
timing inventory and exercises directed architectural effects. The wrapper
simunit covers reset phase synchronization, ready/MR holds, writes, interrupt
frames, WAI wake, and RTI.
These digital bus tests do not model analog standby current or establish full
manual conformance.

You can show your appreciation through
* [Patreon](https://patreon.com/jotego)
* [Paypal](https://paypal.me/topapate)
* [Github](https://github.com/sponsors/jotego)

## Device differences

Item           | MC6801            | MC6805          | HD6301
---------------|-------------------|-----------------|-------
Type           | MCU               | MCU             | MCU
B              | present           | absent
X/S            | 16 bits           | 8 bits
Idx addr.      | 8-bit offset      | 8/16-bit offset

## Device Usage on Arcade Games

### MC6800

Some games from Taito and Atari in the late 1970's used the MC6800. KONAMI's Whizz Quiz (1985) uses it too.

- cball
- destroyr
- destroyr1
- dragrace
- fgoal
- fgoala
- firetrk
- lbeach
- montecar
- orbit
- poolshrk
- proteus3
- sflush
- skydiver
- speedrs
- sprint8
- sprint8a
- superbug
- tank8
- toratora
- triplhnt
- wizzquiz

### MC6801

Two Taito titles. The MCU is referred to as PS4 in the schematics.

- bublbobl
- kicknrun

### MC6803

IREM M62 system runs on this CPU. Currently implemented on MiSTer using [Open Core's CPU68](https://github.com/MiSTer-devel/Arcade-IremM62_MiSTer/blob/master/rtl/6800/cpu68.vhd)

- 10yard
- 10yard85
- 10yardj
- alpha1v
- banctec
- battroad
- bcrusher
- bkungfu
- ddragonba
- dpb7000
- horizon
- kidniki
- kncljoe
- kungfum
- ldrun
- ldrun2
- ldrun3
- ldrun3j
- ldrun4
- ldruna
- lithero
- lotlot
- mc10
- motorace
- mototour
- mpatrol
- mranger
- newtangl
- shtrider
- spelunk2
- spelunkr
- travrusa
- troangel
- vs10yard
- yanchamr
- youjyudn

## 68705

Many Taito titles. Schematics available for


- Arkanoid
- Buggy Challenge
- The Fairy Land Story (JT schematics)


Complete list (trying not to repeat sets from the same machine driver)

- 40love
- alcon
- ark1ball
- arkanoid
- arkatour
- bballs
- bigevglf
- bking3
- bub68705
- buggychl
- bygone
- chaknpop
- changela
- cshootert
- daikaiju
- darktowr
- ddungeon
- elecyoyo
- elevator
- empcity
- fieldday
- flstory
- frontlin
- getstarj
- grdian
- hotsmash
- kikstart
- knightb
- kram
- kram2
- kuniokun
- lkage
- lsasquad
- maniach
- maniach2
- maxaflex
- maxidpkr
- megadpkr
- mexico86
- mf_achas
- mf_bdash
- mf_brist
- mf_flip
- midresb
- ncd16
- nycaptor
- onna34ro
- pbillian
- pipeline
- pitnrun
- pushman
- puzznic
- quizpun
- renegade
- retofinv
- rumba
- sdungeon
- sfposeid
- slapfigh
- solrwarr
- stfight
- tbasebal
- tigerh
- tinstar
- tokio
- topgunnr
- tstrike
- undoukai
- victnine
- wyvernf0
- xsleena
- zookeep
- zookeep3
- a2mouse

### 63701

aliensec
bakutotu
baraduke
berabohm
blastoff
blazer
boxyboy
dangseed
darktowr
ddragon
ddragonb2
ddragonu
ddragonua
ddragonub
ddragonw
ddragonw1
ddungeon
ddungeone
drgnbstr
dspirit
dspirit1
dspirit2
faceoff
galaga88
galaga88a
galaga88j
genpeitd
hopmappy
metrocrs
metrocrsa
mmaze
mmaze2
nkdodge
nkdodgeb
pacland
paclandj
paclandjo
paclandjo2
paclandm
paclandm2
pacmania
pacmaniaj
pacmaniao
pistoldm
puzlclub
quester
questers
roishtar
rompers
romperso
rthunder
rthunder0
rthunder1
rthunder2
rthundera
rvoicepc
shadowld
skykid
skykidd
skykiddx
skykiddxo
skykido
skykids
soukobdx
spdodgeb
splatter
splatter2
splatterj
tankfrce
tankfrce4
tankfrcej
tceptor
tceptor2
tstrike
tstrikea
wldcourt
wndrmomo
ws
ws89
ws90
youkaidk1
youkaidk2

### 63705

an1x
assault
assaultj
assaultp
bubbletr
bubbletrj
burnforc
burnforco
cosmogng
cosmogngj
dirtfoxj
dsaber
dsabera
dsaberj
finalap2
finalap2j
finallap
finallapc
finallapd
finallapjb
finallapjc
finehour
fourtrax
fourtraxa
fourtraxj
gollygho
kyukaidk
kyukaidko
marvland
marvlandup
metlhawk
metlhawkj
mirninja
mirninjaa
ordyne
ordynej
ordyneje
phelios
pheliosj
psr500
psu
rthun2
rthun2j
sgunner
sgunnerj
sy35
valkyrie
winrun
winrun91
winrungp
namcoc65
