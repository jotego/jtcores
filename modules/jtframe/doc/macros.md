# System Name

Macro         |  Usage                  | Default Value
--------------|-------------------------|------------------
CORENAME      | Core name               | Core's folder name
GAMETOP       | Core's game module name | $CORENAME_game(_sdram)

# Build Identity

jtframe sets these macros. The environment variables in the last column replace
the clock and the git commit, so two runs of the same commit give the same output.

Macro              | Value                                      | Override
-------------------|--------------------------------------------|----------------------
DATE               | Build date as YYMMDD                       | SOURCE_DATE_EPOCH
JTFRAME_TIMESTAMP  | Build time in seconds since the Unix epoch | SOURCE_DATE_EPOCH
JTFRAME_COMMIT     | First 7 hex digits of the JTROOT commit    | JTFRAME_SOURCE_COMMIT
JTFRAME_COMMIT_DEC | JTFRAME_COMMIT in decimal                  | JTFRAME_SOURCE_COMMIT

# Other Generated Macros

jtframe also sets these macros. Do not define them in macros.def.

Macro             | Set when                                                  | Value
------------------|-----------------------------------------------------------|-------------------------------------------------------------------
*target*          | always                                                    | The target name in capitals, such as MISTER, set to 1
SEPARATOR         | always                                                    | `-;` for MiSTer and SiDi128, blank for MiST, SiDi and NeptUNO
JTFRAME_MEMGEN    | cfg/mem.yaml exists                                       | Blank. The game module is wrapped by the generated `GAMETOP`
MISTER_FB         | JTFRAME_VERTICAL is set                                   | Blank. Enables the MiSTer frame buffer
BETA              | the core is a beta for the target in `$JTROOT/.beta.yaml` | Blank
JTFRAME_UNLOCKKEY | the core is a beta for the target                         | Beta unlock key, in decimal
JTFRAME_PLL*nnnn* | always                                                    | Blank. Named after JTFRAME_PLL, JTFRAME_PLL6000 when it is not set

# Macros for FPGA Synthesis

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
JTFRAME_180SHIFT         | MiSTer  | Use a DDIO cell instead of the PLL for the SDRAM clock; define under `[mister]`. See [clock selection](sdram.md#sdram-clock-selection) for simulation overrides.
JTFRAME_ARX              | MiSTer  | Defines aspect ratio (default is 4)
JTFRAME_ARY              | MiSTer  | Defines aspect ratio (default is 3)
JTFRAME_BUTTONS          |         | Sets the number of action buttons used (2 by default)
JTFRAME_BUILD_FIRMWARE  |         | Run `make` in the core firmware folder before jtsim and jtcore consume HDL hex files
JTFRAME_CART_OFFSET      |         | Value added to IOCTL address for the cartridge ROM (consoles)
JTFRAME_CHEAT            |         | Enables the [cheat engine](cheat.md)
JTFRAME_CHEAT_SCRAMBLE   |         | Enables cheat firmware encryption
JTFRAME_CLK24            |         | Adds an additional clock input
JTFRAME_CLK48            |         | Adds an additional clock input
JTFRAME_COLORW           |         | Sets the number of bits per color component (default=4)
JTFRAME_CRT480I          | MiSTer  | Includes the 15 kHz interlaced analog converter, selected by [core_mod bit 18](core_mod.md#interlaced-analog-video). Select games with `[video].interleaved_MRAs` in mame2mra.toml to generate separate interlaced MRAs
JTFRAME_CRT480I_RING     | MiSTer  | Source-line buffer depth for JTFRAME_CRT480I (default=96; NARC uses 128)
JTFRAME_DEBUG_VPOS       |         | Row (from the bottom) at which debug information is shown (default=4)
JTFRAME_DIAL             |         | Adds dial_x and dial_y inputs to game module
JTFRAME_DIALEMU_LEFT     |         | Defaults to 5. Button to use to rotate left. That button+1  for right
JTFRAME_DIAL_ANA         |         | The X axis of the left analogue sticks turns the dial at a proportional rate (see inputs.md)
JTFRAME_DIAL_ANA_QUAD    |         | As JTFRAME_DIAL_ANA, with a rate that grows with the square of the stick
JTFRAME_DIAL_EMUSENS     |         | Defaults to 8. Number of pulses per frame using max sensitivity for button emulation
JTFRAME_DIAL_NOJOY       |         | The joystick does not turn the dial (JTFRAME_DIALEMU_LEFT ignored). Mouse and spinner still do
JTFRAME_FLIP_RESET       |         | Varying the flip DIP setting causes a reset
JTFRAME_FORCED_DIPSW     | Pocket  | Forces a fixed value for the DIP switches
JTFRAME_FEEDTHRU         | MiST    | Bypasses video blending hardware. Saves some logic elements
JTFRAME_HEADER           |         | Length of the ROM file header. mame2mra.toml `[header]` describes its contents
JTFRAME_HEIGHT           |         | Sets the video height
JTFRAME_HSIZE_STEP       | MiSTer  | Size change per OSD step, as 1/STEP. Power of two, 64 (1.6%) by default
JTFRAME_HSIZE_DIV        | MiSTer  | clk-to-pixel ratio used by jtframe_hretime; derived from JTFRAME_PXLCLK. Define explicitly for custom pixel clocks; missing both macros warns (except ngp/ngpc)
JTFRAME_HSIZE_DEPTH      | MiSTer  | Automatic. Elastic FIFO depth used by jtframe_hretime
JTFRAME_INPUT_RECORD     | MiST    | Input data is available as NVRAM. Do not define it in the command line, use macros.def. See [debug.md](debug.md)
JTFRAME_INTERLACED       |         | Support for interlaced games
JTFRAME_IOCTL_RD         |         | Enables saving to SD card via NVRAM interface. Set it to the number of bytes to save on MiST. Any value will work for MiSTer
JTFRAME_JOY1_POS         |         | Joystick 1 can be mapped to a different player (see TMNT core)
JTFRAME_JOY_DURL         |         | Joystick lower 4 bits are:  down,  up,    right, left
JTFRAME_JOY_DULR         |         | Joystick lower 4 bits are:  down,  up,    left,  right
JTFRAME_JOY_LRUD         |         | Joystick lower 4 bits are:  left,  right, up,    down
JTFRAME_JOY_LRDU         |         | Joystick lower 4 bits are:  left,  right, down,  up
JTFRAME_JOY_RLDU         |         | Joystick lower 4 bits are:  right, left,  down,  up
JTFRAME_JOY_RLUD         |         | Joystick lower 4 bits are:  right, left,  up,    down
JTFRAME_JOY_UDLR         |         | Joystick lower 4 bits are:  up,    down,  left,  right (default)
JTFRAME_JOY_UDRL         |         | Joystick lower 4 bits are:  up,    down,  right, left
JTFRAME_JOY_B1B0         |         | Swaps the first two buttons
JTFRAME_JOY_B2B1B0       |         | Swaps the first three buttons
JTFRAME_LEVER            |         | Button number (1 = first) that acts as a two-position lever, like a gear shifter. Adds the OSD option *Gear button: Toggle/Hold* (status bit 62). Needs a value: a bare JTFRAME_LEVER is an error. Avoid buttons 1-2 on Pocket (Select+B1/B2 combos) and JTFRAME_CHEAT (bit 62 is cheat flag 30 on Pocket/MiST). See [inputs.md](inputs.md#two-position-levers)
JTFRAME_LIGHTGUN         |         | Enables the crosshair overlay
JTFRAME_LIGHTGUN_ON      |         | Used with JTFRAME_LIGHTGUN, forces crosshair overlay onscreen
JTFRAME_LIGHTGUN_XOFFSET |         | Used with JTFRAME_LIGHTGUN, adds a 9 bit correction value to lightgun X coordinate sent to core
JTFRAME_LIGHTGUN_YOFFSET |         | Used with JTFRAME_LIGHTGUN, adds a 9 bit correction value to lightgun Y coordinate sent to core
JTFRAME_LF_BUFFER        |         | Enables the line-based frame buffer. In MiSTer it can share DDR with JTFRAME_MR_DDRLOAD
JTFRAME_LF_FULLV         |         | Render blanking lines for line-based frame buffer (makes frame longer to process)
JTFRAME_LF_HW            |         | Horizontal address width for the line-based frame buffer (default=9)
JTFRAME_LF_OPAQUE        |         | The core sends every pixel of each line, from zero up to the last one displayed. Only those pixels are copied to the frame buffer, and the line buffer is not cleared. Supported by the DDR and cell RAM frame buffers
JTFRAME_LF_VW            |         | Vertical address width for the line-based frame buffer (default=8)
JTFRAME_LF_ZOOM          |         | Frame buffer scaling support directly by the game module
JTFRAME_LF_SDRAM_BUFFER  | sidi128 | The line-based frame buffer (JTFRAME_LF_BUFFER) is implemented in the second SDRAM. This disables SDRAM rotation, so enable it only in cores that need it
JTFRAME_LITE_KEYBOARD    |         | Disables automatic MAME keys mapping
JTFRAME_LOGO_NOHEX       | Pocket  | Do not display the chip ID on the logo screen
JTFRAME_DIPBASE          | MiST    | Starting base in status word for MiST dip switches. Do not set in [mist] section of macros.def or the MRA will not be correct
JTFRAME_MIST_DIRECT      | MiST    | On by default. Define as 0 to disable. Fast ROM load
JTFRAME_ROMLESS         |         | Core has no ROM set; lets `jtsim` run from `ver/game` with a generated empty `rom.bin`
JTFRAME_MIST_DSP_BLOCKS  | MiST    | Use regular logic to implement DSP blocks if needed
JTFRAME_NOMULTIWAY       |         | Disables 24-way joystick emulation via analog stick
JTFRAME_MOUSE            |         | Enables mouse input. See [inputs.md](inputs.md)
JTFRAME_MOUSE_EMUSENS    |         | Positive 9-bit value for the emulated mouse sensitivity. Default value is 9'h10. MSB should be zero
JTFRAME_MOUSE_NO2COMPL   |         | Mouse input is provided as sign+magnitude instead of default 2's complement
JTFRAME_MOUSE_NOEMU      |         | Disables mouse emulation via joystick
JTFRAME_MR_DDR           | MiSTer  | Defined internally when MiSTer DDR is used. Do not define manually.
JTFRAME_MR_DDRLOAD       | MiSTer  | ROM download process uses the DDR as proxy
JTFRAME_MR_GAME_DDR      | MiSTer  | Game module gets the DDR3 port (ddr_* signals on clk_rom, see sdram.md). Not with rotation, LF buffer or DDR load
JTFRAME_MR_LF_BRAM       | MiSTer  | Use BRAM instead of DDR for JTFRAME_LF_BUFFER. Automatically set when JTFRAME_VERTICAL is also enabled
JTFRAME_MR_FASTIO        | MiSTer  | 16-bit ROM load in MiSTer. Set by default if CLK96 is set
JTFRAME_NO_ANALOGIZER    | Pocket  | Disables analog video output and SNAC controllers through cartridge pins. Defined by default if JTFRAME_RELEASE is not defined
JTFRAME_NO_DB15          | MiSTer  | Disables DB15 controller modules
JTFRAME_NOSTA            |         | jtcore will not check STA and will produce a PASS regardless of it
JTFRAME_EASY_STA         |         | jtcore accepts small negative STA slack down to -0.333 ns
JTFRAME_NOHOLDBUS        |         | Reduces bus noise (non-interleaved SDRAM controller)
JTFRAME_NOHQ2X           | MiSTer  | Disables HQ2X filter in MiSTer
JTFRAME_OSD_FLIP         |         | flip option on OSD
JTFRAME_OSD_LOAD         | MiST(er)| load option shown on OSD (off by default on MiSTer)
JTFRAME_OSD_NOCREDITS    |         | No credits option on OSD
JTFRAME_OSD_NOLOGO       |         | Disables the JT logo as OSD background
JTFRAME_OSD_TEST         |         | Test option on OSD
JTFRAME_OSD_VOL          |         | Show FX volume control on OSD
JTFRAME_OSDCOLOR         |         | Sets the OSD colour. Use 0x30 for red.
JTFRAME_PADDLE           |         | Enables paddle inputs to the game module
JTFRAME_PADDLE_MAX       |         | Maximum paddle value used by jtframe_paddle (mouse-to-paddle emulation)
JTFRAME_PLL              |         | PLL module name to be used. PLL names must end in the pixel clock frequency in kHz
JTFRAME_PLL_TUNE         | MiSTer  | Enables live game-PLL speed tuning. Adds the CRT clock OSD option on status bits 13:15; the target must provide a reconfigurable PLL implementation.
JTFRAME_PXL_DIV          |         | Explicit system-clock cycles per pixel; supports odd divisors. Supplies default JTFRAME_HSIZE_DIV. See [clocks](clocks.md)
JTFRAME_PXLCLK           |         | 6, 8 or 16. Defines the nominal pixel clock in MHz; 16 requires JTFRAME_SDRAM96. See [clocks](clocks.md)
JTFRAME_RATE             |         | Expected video refresh rate in Hz. Verilator `jtsim` checks this when the core produces frames.
JTFRAME_RELEASE          |         | Disables debug control via keyboard
JTFRAME_RFSH_WC          |         | Automatic. Used by SDRAM refresh in jtframe_board
JTFRAME_RFSH_N           |         | Automatic. Used by SDRAM refresh in jtframe_board
JTFRAME_RFSH_M           |         | Automatic. Used by SDRAM refresh in jtframe_board
JTFRAME_ROTATE           |         | Enables more rotate options in the OSD
JTFRAME_SAVEGAME         |         | Enables game saving options in the OSD
JTFRAME_SCAN2X_NOBLEND   | MiST    | Disables pixel blending
JTFRAME_SRAM             | Pocket  | Enables SRAM ports at the game module
JTFRAME_SDRAM_XL         | MiSTer  | Enables 128MB SDRAM
JTFRAME_SDRAM96          |         | SDRAM is clocked at 96MHz and the clk input of game is 96MHz
JTFRAME_SHADOW           | MiSTer  | Start address for SDRAM shadowing and dump as NVRAM
JTFRAME_SHADOW_LEN       | MiSTer  | Length in bits of the shadowing. See [sdram.md](sdram.md)
JTFRAME_SHIFT            |         | Target-defined SDRAM phase/timing selection. See [clock selection](sdram.md#sdram-clock-selection).
JTFRAME_SIGNALTAP        |         | Enables SignalTap QSF merge in `jtcore`; set by `jtcore --signaltap` or define in `macros.def`
JTFRAME_SIGNED_SND       |         | Set to 0 if the game only uses unsigned sound sources
JTFRAME_SKIP             |         | If defined, jtcore will not compile the core and just return a PASS
JTFRAME_SKIP_RATE_TEST   |         | Documents that the core needs software-programmed video counters, so Verilator `jtsim` skips the `JTFRAME_RATE` check.
JTFRAME_SND48K           |         | Enables a stereo 20kHz filter, 2kHz pass-band. Core's sample signal must be 48kHz and clk_sys=48MHz!
JTFRAME_STATUS           |         | Game module will receive an 8-bit address and can output 8-bit data in response
JTFRAME_STEREO           |         | Enables stereo sound (snd_left/right outputs from game module instead of single snd)
JTFRAME_UART             |         | Connects the UART pins to the game module (see [inputs.md](inputs.md))
JTFRAME_VERTICAL         |         | Enables support for vertical games
JTFRAME_WIDTH            |         | Sets the video width

# Core-specific OSD Items

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
CORE_OSD                 |         | Adds an option to the OSD

Example from the JTCPS core:

`CORE_OSD=O5,Turbo,Off,On;`

Follow the character coding documented in [osd.md](osd.md)


# Device Selection

The wrappers jtframe_m68k and jtframe_z80 offer a uniform interface for
different underlying modules.

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
JTFRAME_VZ80             |         | Selects the Verilog translation of T80 VHDL code
JTFRAME_J68              |         | Selects J68_CPU as M68000 module (default fx68k)

# SDRAM Banks

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
JTFRAME_BA1_START        |         | Start of bank 1
JTFRAME_BA2_START        |         | Start of bank 2
JTFRAME_BA3_START        |         | Start of bank 3
JTFRAME_BA1_WEN          |         | Enables writing on bank 1
JTFRAME_BA2_WEN          |         | Enables writing on bank 2
JTFRAME_BA3_WEN          |         | Enables writing on bank 3
JTFRAME_PROM_START       |         | PROM signals starts here
JTFRAME_SDRAM_ADQM       | MiSTer  | A12 and A11 are equal to DQMH/L
JTFRAME_SDRAM_BWAIT      |         | Adds a wait cycle in the SDRAM
JTFRAME_SDRAM_CHECK      |         | Double check SDRAM data through modules (slow)
JTFRAME_SDRAM_DEBUG      |         | Outputs debug messages for SDRAM during simulation
JTFRAME_SDRAM_CACHE      |         | Automatically defined when `sdram.cache-lanes` is used in `mem.yaml`; selects the cache-lane SDRAM controller path
JTFRAME_SDRAM_LARGE      | MiSTer  | Enables 64MB access to SDRAM modules
JTFRAME_SDRAM_MUXLATCH   |         | Extra latch for SDRAM mux for <64MHz operation
JTFRAME_SDRAM_NO_DWNRFSH |         | No refresh during download (non-interleaved SDRAM controller)
JTFRAME_SDRAM_REPACK     |         | Extra latch stage at SDRAM mux output

# Clock Frequency Macros

These macros are generated automatically by jtframe.

Macro                    |  Usage
-------------------------|----------------------
JTFRAME_MCLK             | Automatic macro holding the master clock frequency in Hz
JTFRAME_NTSC             | 40-bit phase increment for [MikeS11's YC module](https://github.com/MikeS11/MiSTerFPGA_YC_Encoder?tab=readme-ov-file)
JTFRAME_PAL              | 40-bit phase increment for YC module
JTFRAME_PAL_LEN          | Use as COLORBURST_RANGE for YC module on PAL mode
JTFRAME_NTSC_LEN         | Use as COLORBURST_RANGE for YC module on NTSC mode

# SDRAM64

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
JTFRAME_BA0_AUTOPRECH    |         | Enables auto precharge on bank 0
JTFRAME_BA0_LEN          |         | Sets bank 0 read burst size in bits: 16, 32 or 64 (default 32)
JTFRAME_BA1_AUTOPRECH    |         | Enables auto precharge on bank 1
JTFRAME_BA1_LEN          |         | Sets bank 1 read burst size in bits: 16, 32 or 64 (default 32)
JTFRAME_BA2_AUTOPRECH    |         | Enables auto precharge on bank 2
JTFRAME_BA2_LEN          |         | Sets bank 2 read burst size in bits: 16, 32 or 64 (default 32)
JTFRAME_BA3_AUTOPRECH    |         | Enables auto precharge on bank 3
JTFRAME_BA3_LEN          |         | Sets bank 3 read burst size in bits: 16, 32 or 64 (default 32)

These sizes apply to all clients in the bank. See
[SDRAM ROM caches and burst sizes](rom-caches.md) for their interaction with
client data widths and cache settings.

# SDRAM ROM/RAM Modules

Macro                    | Target  |  Usage
-------------------------|---------|----------------------
JTFRAME_SDRAM_TOGGLE     |         | Consider a CS toggle automatically after SDRAM is ready (experimental)

# Simulation-only Macros

The following macros only have an effect if SIMULATION is defined.

Macro                    | Target  |  Usage
-------------------------|---------|---------------------------------------------
DUMP_6809                |         | Generates a m6809.log during simulation with register dumps
DUMP_VIDEO               |         | Enables video dump to a file
DUMP_VIDEO_FNAME         |         | Internal. Do not assign.
JTFRAME_DUAL_RAM_DUMP    |         | Enables dumping of RAM contents in simulation
JTFRAME_SAVESDRAM        |         | Saves SDRAM contents at the end of each frame (slow)
JTFRAME_SDRAM_STATS      |         | Produce SDRAM usage data during simulation
JTFRAME_SIM96            |verilator| Produces the clk96 clock input to the game module when JTFRAME_SDRAM96 is not set
JTFRAME_SIM_CH_RAW       |         | Creates binary files with raw audio data for each channel. Automatically enabled when logic waveforms are dumped.
JTFRAME_SIM_DEBUG        |verilator| Assign to debug_bus and then increase each frame. See [debug.md](debug.md)
JTFRAME_SIM_DIPS         |         | DIP switch values for simulation. Use 0x... for verilator sims
JTFRAME_SIM_GFXEN        |         | Sets the gfx_en value (4 bits). See [debug.md](debug.md)
JTFRAME_SIM_IODUMP       |verilator| Frame at which an ioctl_ram read is run. Outputs to dump.bin (JTFRAME_IOCTL_RD needed)
JTFRAME_SIM_LOAD_EXTRA   |         | Extra wait time when transferring ROM in simulation
JTFRAME_SIM_ROMRQ_NOCHECK|         | Disable protocol checking of romrq
JTFRAME_SIM_RTC          |         | RTC value at reset, three-byte value: hours-minutes-seconds
JTFRAME_SIM_SDRAM_NONSTOP|modelsim | SDRAM model will not stop the simulation for timing violations
JTFRAME_SIM_SKIP_FRAME_DUMP|verilator| Skip the generic Verilator harness frame image dump/conversion path
JTFRAME_SIM_SKIP_VSIZE   |verilator| Skip the frame-size assertion in the generic Verilator harness
JTFRAME_SIM_SLOWLOAD     |verilator| slows down the ROM load in case the core needs extra time
JTFRAME_SIM_SNDEN        |verilator| Enable sound channels (bits active high) following the order in mem.yaml
LOADROM                  |         | Sends ROM data via serial interface. Set by `jtsim -load`
SIM_LOAD_PROM            |         | Manually enable it to force PROM load on offset-header cores (like JTS18)
SIMSCENE                 |         | Set when jtsim is called with -scene
SIMULATION               |         | Enables simulation features
VERILATOR_KEEP_AUDIO     |verilator| Keeps all the audio mixing generated by mem.yaml
VERILATOR_KEEP_CEN       |verilator| Keeps all the cen signals generated by mem.yaml
VERILATOR_KEEP_CPU       |verilator| Keeps CPU signals (Z80/M6809/M68000) during simulation
VERILATOR_KEEP_SDRAM     |verilator| Keeps SDRAM signals in the game_sdram.v module (mem.yaml)
VERILATOR_KEEP_VTIMER    |verilator| Keeps jtframe_vtimer signals
VERILATOR_KEEP_LFBUF     |verilator| Keeps frame buffer internals
VIDEO_START              |         | First frame for which video output is provided use it to prevent a split first frame

# Credits

JTFRAME_CREDITS is always enabled if JTFRAME_CHEAT is defined

Macro                    | Target  |  Usage
-------------------------|---------|---------------------------------------------
JTFRAME_CREDITS          |         | Adds credits screen. Enabled for releases in MiSTer, SiDi128 and Pocket target.def; cores can override it
JTFRAME_CREDITS_AON      |         | credits screen is always on
JTFRAME_CREDITS_PAGES    |         | Generated from the number of rows in cfg/msg

### MiSTer regression transport

`JTFRAME_REGRESSION` enables the MiSTer CAB replay bridge and exact native
capture transport on normal full-HDMI builds. It is supplied by the MiSTer
target default, so release builds and ordinary `jtcore <core> -mr` builds get
the capability without per-core configuration. The default is target-only;
MiST, SiDi/SiDi128, and Pocket builds do not acquire it. SiDi128's existing
end-user screenshot path is unchanged.

MiSTer quick builds that omit HDMI (`-mrq`, `-qq`, and credits builds) remove
`JTFRAME_REGRESSION` after macro parsing, even if it was explicitly defined.
Standalone `-q` retains HDMI and keeps regression support. Use
`jtcore <core> -mr -u JTFRAME_REGRESSION` to disable it in a full-HDMI build;
the usual presence semantics apply, so `JTFRAME_REGRESSION=0` is still enabled.
Exact capture is unavailable for CRT480I and interlaced builds. Native vertical
capture requires the existing Video Rotate screen option to be off; rotated,
scan line, forced scan doubler and gamma modes are rejected at runtime.

The capture writer uses the core's video DDR port, so MiSTer builds also remove
`JTFRAME_REGRESSION` from cores that use DDR continuously for video: a
`JTFRAME_LF_BUFFER` kept in DDR (vertical cores move it to BRAM) or
`JTFRAME_MR_GAME_DDR`.

### JTFRAME_REMOTE

Enables the paired remote video-capture and CAB input/dump interfaces on the
MiST-family user-I/O SPI path. The macro is used once at the capture-instance
boundary; shared board input and joystick logic remains CAB-aware and receives
constant-zero controls when remote support is disabled. The boundary passes
the existing feature mask (`0x001e0000`) into user-I/O, where constant feature
gates remove the remote SPI handlers when disabled. Capture uses RGB444 for
`COLORW<=4` and RGB555 for `COLORW>=5`, selected at compile time. SiDi128
enables this macro by default in both debug and release builds. See
[video capture](video-capture.md) and [CAB stream](cab-stream.md).
