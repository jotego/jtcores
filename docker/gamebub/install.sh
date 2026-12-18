#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
installer=${1:-/private/tmp/FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin}
if [[ ! -r "$installer" || ! -f "$installer" ]]; then
    echo "Expected AMD's 2025.2 Linux web installer at $installer" >&2
    echo "Usage: $0 /path/to/FPGAs_AdaptiveSoCs_Unified_SDI_2025.2_1114_1111_Lin64.bin" >&2
    exit 1
fi
installer="$(cd "$(dirname "$installer")" && pwd)/$(basename "$installer")"
base=gamebub-build:2025.2
stage=${2:-$(mktemp -d "${TMPDIR:-/tmp}/gamebub.XXXXXX")}
mkdir -p "$stage"
stage=$(cd "$stage" && pwd)
echo "Vivado staging directory: $stage"
docker build --platform linux/amd64 -t "$base" "$here"

# Mount the installer read-only. Keep AMD's authentication token, logs and
# extracted installer in a temporary home excluded from the image snapshot.
docker run --rm -it --platform linux/amd64 --log-driver none --tmpfs /root:exec,size=2g \
    --mount "type=bind,src=$stage,dst=/opt/Xilinx" \
    --mount "type=bind,src=$installer,dst=/web.bin,readonly" \
    --mount "type=bind,src=$here/install_config.txt,dst=/config.txt,readonly" \
    --mount "type=bind,src=$here/check.tcl,dst=/check.tcl,readonly" \
    "$base" bash -ec '
        # SHA-256 from the AMD 2025.2 Linux web installer digest.
        echo "fb16c76a47aec8903e0f90bdfd168176bef558a12f77f6fc103b20aa8647c140  /web.bin" | sha256sum -c -
        bash /web.bin --keep --noexec --target /root/web
        cd /root/web
        echo "Game Bub | Vivado ML Standard 2025.2 | XC7A100T only"
        echo "Review AMD and third-party license terms before proceeding."
        echo "https://docs.amd.com/r/2025.2-English/ug973-vivado-release-notes-install-license/Running-the-Installer"
        read -r -p "Do you agree to XilinxEULA and 3rdPartyEULA? Type yes to install: " consent
        [[ "$consent" == yes ]] || exit 1
        until ./xsetup --batch AuthTokenGen; do
            read -r -p "Retry AMD sign-in? Type yes to retry: " retry
            [[ "$retry" == yes ]] || exit 1
        done
        until ./xsetup --batch Install --agree XilinxEULA,3rdPartyEULA --config /config.txt; do
            read -r -p "Retry download with this login? Type yes to retry: " retry
            [[ "$retry" == yes ]] || exit 1
        done
        echo "Checking Vivado and the Game Bub device..."
        vivado -mode batch -nojournal -nolog -source /check.tcl
    '
"$here/pack.sh" "$stage"
