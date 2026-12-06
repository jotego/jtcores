# Parses the core's YAML file to generate RTL files.

The YAML file name must be `mem.yaml` and be stored in `cores/corename/cfg`.
The output files are stored in cores/corename/target where target is
one of the names in the $JTFRAME/target folder (mist, mister, etc.).

## Audio Connections

- If both outputs of YM3012 are connected to the same summing net at an opamp input use the resistance value of one of the outputs as rsum.

Example with YM3012 having both channels connected to the summing net via:

- 1kOhm, 33pF parallel, 1kOhm, 4.7uF series, 1.2kOhm

The RC resistance is the parallel equivalent of 1k and 1+1.2.

``` YAML
- {name: fm,  module: jt51, rsum:  3.2k,  rc: [{ r:  687, c: 33n  }, {r: 1rout, c: 2.2n }] }
```

- If only one output of YM3012 is connected to the summing net, set the pregain to 0.5

``` YAML
- {name: fm,  module: jt51, rsum:  3.2k,  rc: [{ r:  687, c: 33n  }, {r: 1rout, c: 2.2n }], pre: 0.5 }
```


- For K007232, the output of jt007232 can be taken as two separate channels or a mixed one. The mixed one does not attenuate each channel, so it can clip. On the board, each channel will have its own DAC

## mem.yaml Schema

### Top-level keys

- `include`: list of YAML fragments to merge before the current file.
  - `core`: read the file from another core's `cfg` folder.
  - `file`: file name in the `cfg` folder (default `mem.yaml`). `{ core: cps1, file: sdram.yaml }` reads `cores/cps1/cfg/sdram.yaml`.
- `params`: macro `name/value` pairs available in `sdram.cache-lanes.at.offset`/`sdram.cache-lanes.at.length` and other expressions.
- `download`: controls optional download path transforms.
  - `pre_addr`, `post_addr`, `post_data`: booleans.
  - `noswab`: disable byte swapping in the download path.
  - `prom`: MAME regions of `[header] offset.regions` sent to `prom_we`. See [header table destinations](#header-table-destinations).
- `ports`: additional explicit ports for the game module.
- `game`: override the default game module name.
- `clocks`: map of source clocks (`clk24`, `clk48`, `clk96`, `clk`) to lists of generated CEN definitions.
- `audio`: audio mixing/filter setup (`channels`, optional `pcb`, global `rc`, etc.).
- `sdram`: bank-based SDRAM map or cache-lane map, but never both.
- `bram`: list of BRAM/ROM/PROM blocks.

### Full example

```YAML
# Optional: include support files
include:
  - { core: cop }
  - { file: ../../cop/cfg/mem.yaml }

params:
  - { name: V_OFFS, value: "(`VTABLE_START-`JTFRAME_BA2_START) >> 1" }
  - { name: SPR_OFFS, value: "(`SPRITE_START-`JTFRAME_BA3_START) >> 1" }

download:
  pre_addr: false   # pass transformed pre-address into jtframe_dwnld
  post_addr: false  # pass transformed address into SDRAM slot arbiter
  post_data: false  # pass transformed data into SDRAM slot arbiter
  noswab: false
  prom: [ firmware ]  # header table regions sent to prom_we

ports:
  - { name: foo_data, msb: 15, lsb: 0 }
  - { name: foo_cs }
  - { name: foo_ready, input: true }

game: mygame

clocks:
  clk48:
    - freq: 24000000
      gate: [ main, snd ]
      outputs: [ cen24, cen12 ]
    - freq: 3579545
      mul: 1
      div: 16
      outputs: [ cen_fm, cen_fm2 ]

audio:
  rsum: 1k
  gain: 1.2
  rsum_feedback_res: false
  mute: true
  rc: { r: 1k, c: 1n }
  pcb:                          # gains selected by the PCB index in the MRA header, unused indices take entry 0
    - { machine: pacland, rfb: 10k, rsums: [ 7.1k, 12.25k ], pres: [ 1.0, 0.19 ], gain: 1.5 }
  pcb_offset: 0                 # header byte with the PCB index, as { pcb_id=true, offset=0 } in mame2mra.toml
  channels:
    - name: fm
      module: jt51
      rsum: 3.2k
      rout: 100k
      pre: 0.5
      vpp: 5
      data_width: 16
      stereo: true
      unsigned: false
      rc_en: true
      rc:
        - { r: 1k, c: 33n }
        - { r: 1rout, c: 2.2n }
      dcrm: true
      fir: myfilter.csv
      # Or use sallen-key: { R1: 5.6k, R2: 10k, R3: 5.6k, C1: 22n, C2: 4.7n }

sdram:
  big_endian: true              # cache-lane mode only
  burst: 128k                   # optional burst size in bytes (must be power of two)
  banks:
    - buses:
      - name: tiles
        addr_width: 18
        data_width: 16
        offset: V_OFFS
        latch: TILES_LATCH
        cache_size: 4
        rw: false
        do_not_erase: true
        gfx_sort: hvvvh
        gfx_sort_en: video_en
        simfile:
          name: tiles.bin
          big_endian: false
      - name: obj
        addr_width: 20
        data_width: 8
        when: [MISTER]
        cs: obj_cs
        addr: obj_addr
      - name: snd
        addr_width: 19
        offset: SND_OFFSET
        region: audiocpu  # or { name: gfx, interleave: 8MB }
  cache-lanes:
    - name: pcm
      data_width: 32
      blocks:
        count: 8
        size: 1kB
      rw: true
    - name: sprites
      data_width: 128
      blocks:
        size: 2kB
        select:
          - count: 16
          - when: [ SIDI128 ]
            count: 8
      at:
        bank: 2
        offset: SPR_OFFS
        length: 8MB
      simfile:
        name: sprite_cache.bin
        big_endian: true
        data_type: u32

bram:
  - name: workram
    size: 32kB               # either size *or* addr_width
    data_width: 8
    rw: true
    we: ram_we
    addr: ram_addr
    din: ram_din
    dout: ram_q
    simfile: { big_endian: true }
    ioctl:
      save: true
      restore: true
      order: 0
      unless: [ JTFRAME_RELEASE ]
      when: [ SIDI ]
    dual_port:
      name: video
      addr: video_ram_addr
      din: video_ram_din
      dout: video_ram_dout
      rw: true
      we: video_ram_we
  - name: mcu_rom
    addr_width: 12
    data_width: 8
    simfile: {}
    rom:
      offset: 0
  - name: prom_data
    addr_width: 11
    data_width: 8
    prom: true
```

### Validation and defaults

- Unknown and repeated keys are rejected with an error that gives the key and its line. `mem.yaml` keys are strict, and so are those of `files.yaml`, `mmr.yaml` and the ucode YAML files.
- `sdram.banks` and `sdram.cache-lanes` are mutually exclusive.
- `sdram.banks` must contain **1–4** banks.
- `sdram.cache-lanes` must contain **1–8** entries.
- `cache-lanes[].blocks` normally defines `count` and `size` directly. It may also use `select`, applied in order, where each entry can override `count` and/or `size` when its `when`/`unless` macro conditions match.
- `include` entries are loaded then the active `mem.yaml` is reapplied to allow overrides.
- `params` values are evaluated as macro expressions when `cache-lanes` use `at.offset`/`at.length`.
- ROM-less cores may omit `download`; a single RW cache lane with `flush.enable`
  is valid when the core only needs SDRAM communication at runtime.
- `clocks` is a map from base-clock names to lists of entries. The documented base clocks are `clk24`, `clk48`, `clk96`, and `clk`.
- For `clocks`, each entry supports:
  - `outputs`: required list of one or more names. The first output runs at the requested rate; each later output is divided by two from the previous one.
  - `gate`: optional list of SDRAM bus names. Each name expands to `(<name>_cs & ~<name>_ok)`.
  - `freq`: optional absolute frequency string. Accepted forms include `3579545`, `8e6`, `12M`, `12.5kHz`, and `8 MHz`.
  - `mul`, `div`: optional integer factors for the fractional enable generator.
- If an output name does not already contain `cen`, the generator appends `_cen`.
- If both `mul` and `div` are non-zero, they take precedence. Otherwise both are derived from `freq`.
- `freq` suffixes are case-sensitive: `p`, `n`, `u`, `m`, `k`, `M`, `G`, `T`, with optional `Hz`. Values below `1 Hz` are rejected.
- Base-clock remapping depends on `JTFRAME_SDRAM96`:
  - without `JTFRAME_SDRAM96`, `clk48` becomes `clk`.
  - with `JTFRAME_SDRAM96`, `clk96` becomes `clk`.
- SDRAM bus settings:
  - `banks[].buses[].data_width` supports **8**, **16**, **32**, and **64**.
    The 64-bit client requires the large-cache support from
    [PR #1685](https://github.com/jotego/jtcores/pull/1685), a string
    `cache_size` and an explicit `JTFRAME_BAn_LEN=64` for its bank.
  - bus `addr_width` is counted in 16-bit words (LSB is bank address bit 0 for 8-bit, bit 1 for 16/32-bit).
  - `latch` passes a per-slot `SLOTn_LATCH` parameter into the generated SDRAM helper for read-only buses.
  - in a bank with `JTFRAME_BAn_LEN=64`, the `offset` of every read-only bus must be a multiple of
    4 words, because the burst wraps inside a 4-word block of the SDRAM address. Simulations of the
    two-entry ROM buffer (no string `cache_size`) stop with an
    error otherwise.
  - A positive integer `cache_size` counts cached client words, not bytes;
    `0` or an omitted setting selects the legacy two-block ROM burst buffer.
    A string `cache_size`, such as
    `1kB` or `32kB`, selects a direct-mapped BRAM cache for a read-only ROM
    bus. It must be an exact power of two, at least 1 kB, and no more than one
    eighth of the bus address space (for example, `addr_width: 20` permits up
    to 128 kB). Its cache line is the bank burst (16, 32, or 64 bits); read/write
    buses are rejected. See [SDRAM ROM caches and burst sizes](rom-caches.md)
    for the three cache paths, supported widths, tags and sizing examples.
  - `transform` is **not implemented** yet: the key is rejected. The intended design:
    `transform: true` (requires a string `cache_size`) exposes the large cache's
    line-fill address to the game module as `<name>_pre_addr` and takes the
    SDRAM-side address back on `<name>_post_addr` — the same concept as the
    download's `post_addr`. The core can thus place an address transform between
    the cache and the SDRAM, e.g. the descrambler of a CPU with on-chip ROM
    decryption: the cache keys on the CPU-side address (where code locality
    lives), the ROM stays in its native layout, and the scrambler runs on every
    miss fill as it does on the real bus. The transform **must be combinational**
    (`assign` or `always @*`): a registered transform lags the request by one
    clock and the SDRAM controller can capture a stale address. It must also
    keep the words of a line adjacent; with the burst equal to the data width
    every line is a single word, so any word-level transform is valid. Supported
    on banks with up to two buses.

    ```yaml
    sdram:
      banks:
        - buses:
            - name: main
              addr_width: 20
              data_width: 32
              cache_size: 4kB
              transform: true
    ```
    ```verilog
    // in the game module: pre_addr -> scrambled SDRAM address, combinational
    assign main_post_addr = { main_pre_addr[24:19], scramble(main_pre_addr[18:1]),
                              main_pre_addr[0] };
    ```
  - `do_not_erase` is only meaningful for writable SDRAM banks.
  - `gfx_sort` is limited to supported patterns (`hvvv`, `hvvvv`, `hhvvv`, `hhvvvv`, `vhhvvv` and `x` variants).
  - `region` loads a MAME region at the bus' bank and `offset`. See [header table destinations](#header-table-destinations).
- Cache-lane settings:
  - supported lane widths are **8/16/32/64/128**.
  - `blocks.size` must be power-of-two, >=16, and parseable with exact suffixes `B`, `k`, `kB`, `M`, `MB`.
  - with `at` omitted, the lane spans full SDRAM space and the generator creates a full-address map.
  - only lanes `0..3` may set `rw: true`.
  - `sdram.burst` sets burst length and must be power of two (default derives from largest lane).
- BRAM settings:
  - `size` and `addr_width` are mutually exclusive; if `size` is used it must be power-of-two, greater than zero, and <=512kB.
  - `latch` may be absent, `none`, `inputs`, `outputs`, or `all`. `inputs` registers address/data/write controls before the RAM; `outputs` registers output data after the RAM. Each selected latch adds one clock cycle, so `all` adds two.
  - `dual_port.latch` uses the same values and applies independently to the auxiliary port.
  - `simfile.big_endian` is supported only for 16/32-bit BRAM and is rejected for 8-bit.
  - `prom: true` requires `data_width <= 8`.
  - `ioctl.order` defines file ordering for `dump2bin.sh`.
  - `rom.offset` is in `prog_addr<<1` space, with bank bits in `[24:23]` for MiST-family ROM layouts.
- BRAM `ioctl` and `dual_port` entries support `when`/`unless` as conditionals.
- `sdram.big_endian` affects cache-lane data ordering; for 32-bit cache lanes, it controls which SDRAM word becomes `dout[31:16]`.

### Resets

The game module gets `rst`, `rst24` and `rst48` through `jtframe_rsthold`, which keeps them
high while the wrapper erases the read/write SDRAM buses after the download. `rst96` is passed
through: the wrapper never holds it.

### Header table destinations

Cores that list `[header] offset.regions` in `mame2mra.toml` get the start of each listed region in the
ROM header. By default entry *k* goes to bank *k* and entries from 4 on go to `prom_we`. The bus key
`region` and `download.prom` give each entry its own destination instead:

```yaml
download:
  prom: [ firmware ]                  # entries sent to prom_we
sdram:
  banks:
    - buses:
        - { name: snd, addr_width: 19, offset: SND_OFFSET, region: audiocpu }
    - buses:
        - { name: pcm, addr_width: 18, region: oki }
    - buses:
        - { name: obj0, addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }
    - buses:
        - { name: obj1, addr_width: 24, data_width: 32, region: { name: gfx, interleave: 8MB } }
```

- The region is loaded at the bus' bank and `offset`. The offset must be a parameter name.
- Once either key is used, every region in `offset.regions` must be claimed by a bus or listed in
  `download.prom`. Names in `download.prom` that the TOML does not list are ignored, so one fragment
  can serve cores with and without that region. A region cannot be claimed and listed in `prom` at once.
- Several buses may claim one region if they agree on bank and offset. Read/write claims,
  `cache-lanes`, `JTFRAME_SDRAM_XL` and more than eight listed regions are rejected, and so is
  `gfx_sort` on any bus of the core, whether it claims a region or not.
- `interleave`: a region claimed in two adjacent banks with the same size is dealt to them in turns,
  starting with the lower bank, in pieces of that size. Each bank stores its pieces contiguously.
  The size is a power of two from 2 bytes to the bank size. Interleaved claims cannot have `offset`.
- Bytes before the first listed region go to bank 0, offset 0.
- The TOML used is always that of the core being generated, also for regions claimed in included fragments.
- Cores that use neither key get the same files as before. See [sdram.md](sdram.md#header-table-destinations)
  for the generated `jtframe_dwnld` parameters.
