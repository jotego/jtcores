# Game Bub FPGA builds

[Game Bub](https://docs.gamebub.net/developing-cores/overview/) requires Vivado
2023.2 or newer with Artix-7 support and Python 3.12 or newer. This setup uses
[2025.2 ML Standard](https://docs.amd.com/r/2025.2-English/ug973-vivado-release-notes-install-license/Supported-Devices)
for the framework's `xc7a100tcsg324-1`. The Linux binaries are x86-64.
Docker Desktop on Apple Silicon uses emulation.

## Space and scope

The Rev 4 example build on Docker Desktop used a **9.66 GB** local image
and a **1.07 GB** dependency cache. Allow extra space for each core's build
outputs. Rebuilding the image from AMD's installer used about **69 GiB of
temporary host space** and requires about 19 GiB free inside Docker for
packaging. Existing images can build cores without the staging disk.

This image is for RTL synthesis, implementation and bitstream generation.
It retains XPM and excludes the general Xilinx IP catalog, XSim, HLS,
hardware server and other device families. The startup warning about the
missing HLS directory is expected. If a custom core uses catalog IP, adjust
[omit.txt](omit.txt) and repackage from a staged installation.

## Install locally

Download the [2025.2 Linux web installer](https://account.amd.com/en/forms/downloads/xef.html?filename=FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin)
from [AMD](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/development-tools/2025-2.html).
Use the base release. Updates, Lab Edition and the full archive have different
contents. From this repository's root, run in an interactive terminal:

```sh
./docker/gamebub/install.sh ~/Downloads/FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin
```

With no argument the script looks for the same file under `/private/tmp`.
The optional second argument is an empty staging directory on a case-sensitive
filesystem with room for both the download and installation. By default the
script creates one under `$TMPDIR`. On macOS use a case-sensitive APFS volume
shared with Docker Desktop, for example a sparse disk image.

On a Mac with limited Docker storage, use these commands in place of the
single command above. The sparse image grows as files are written. Its 110 GiB
capacity is a limit on temporary storage, separate from the final Docker image.

```sh
scratch=$(mktemp -d /private/tmp/gamebub.XXXXXX)
mkdir "$scratch/stage"
hdiutil create -size 110g -type SPARSEBUNDLE -fs 'Case-sensitive APFS' \
  -volname GameBubStage "$scratch/amd.sparsebundle"
hdiutil attach -nobrowse -mountpoint "$scratch/stage" "$scratch/amd.sparsebundle"
./docker/gamebub/install.sh ~/Downloads/FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin \
  "$scratch/stage/Xilinx"
```

The script builds `gamebub-build:2025.2`, checks the [installer digest](https://download.amd.com/opendownload/installer/FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin.digests),
asks for license acceptance and runs AMD's interactive login. The installer
and temporary home containing the login token are mounted outside the saved
image. AMD matches device names by prefix, so the configuration selects
`xc7a100t` and explicitly disables the `xc7a100tl` and `xc7a100ti` variants.
It also disables DocNav, Model Composer, Vitis and all other optional families.

The script checks Vivado and the exact part, then packages a subset of the
installed `2025.2` directory in `gamebub-vivado:2025.2`. The download cache
stays outside the image. The image preloads Ubuntu's `libudev.so.1` to avoid
an allocator crash in Vivado's host enumeration during `launch_runs`.
The packaging step checks for three times the selected size plus 2 GiB free
in Docker for temporary layers. Keep the image private. If packaging fails, retry with
`./docker/gamebub/pack.sh /path/to/staging-directory` without signing in again.
After verifying a bitstream, detach the temporary volume with
`hdiutil detach "$scratch/stage"` and discard the temporary `amd.sparsebundle`.

## Build a JTFRAME core

The local installation provides the base images for the
[JTFRAME target and the smaller CI image](../../modules/jtframe/target/gamebub/README.md).
From a JTCORES checkout, use the standard build command.

```sh
source setprj.sh
jtcore gng -t gamebub
```

## Build the standalone example

In a Game Bub core checkout with the framework submodule initialized, run:

```sh
docker run --rm --init --shm-size=1g --platform linux/amd64 -v "$PWD:/work" -v gamebub-cache:/root/.cache \
  gamebub-vivado:2025.2 ./mill --no-server root.buildCore --target gamebub_rev4
```

The [official example](https://github.com/gamebub/core-example) writes
`build/DemoCore-gamebub_rev4/DemoCore-gamebub_rev4.bit`. Mill downloads
project dependencies on first use. Select `gamebub_rev2` for a Rev 2 device.

To test SystemVerilog generation in the example before installing Vivado:

```sh
docker run --rm --platform linux/amd64 -v "$PWD:/work" -v gamebub-cache:/root/.cache \
  gamebub-build:2025.2 ./mill --no-server root.runMain \
  platform.handheld.HandheldTop DemoCore 4 --target-dir=/work/build/rtl-test
```
