#!/usr/bin/env bash
set -euo pipefail

# Copy just the installed toolchain into a clean base. This excludes the AMD
# installer, authentication files, download cache and uninstall database.
here=$(cd "$(dirname "$0")" && pwd)
stage=$(cd "${1:?Pass the Vivado staging directory}" && pwd)
image=gamebub-vivado:2025.2
test -x "$stage/2025.2/Vivado/bin/vivado" || {
    echo "Missing Vivado in $stage/2025.2" >&2
    exit 1
}

cid=$(docker create --platform linux/amd64 --tmpfs /root:exec \
    --mount "type=bind,src=$stage/2025.2,dst=/payload,readonly" \
    --mount "type=bind,src=$here/omit.txt,dst=/omit.txt,readonly" \
    --mount "type=bind,src=$here/check.tcl,dst=/check.tcl,readonly" \
    gamebub-build:2025.2 bash -eoc pipefail '
        cd /payload
        # Check before copying. Allow for the writable container, the image
        # snapshot and a compressed layer during docker commit.
        used=$(du --apparent-size -sk -X /omit.txt . | cut -f1)
        free=$(df -k --output=avail /opt | tail -1)
        echo "Selected $((used / 1024)) MiB of tools, $((free / 1024)) MiB free in Docker"
        if (( 3 * used + 2097152 > free )); then
            echo "Insufficient Docker space for packaging. Staged installation is intact." >&2
            exit 1
        fi
        mkdir -p /opt/Xilinx/2025.2
        tar -cf - -X /omit.txt . | tar -xf - -C /opt/Xilinx/2025.2
        cd /root
        vivado -mode batch -nojournal -nolog -source /check.tcl
    ')
trap 'docker rm -f "$cid" >/dev/null' EXIT
docker start -a "$cid"
[[ "$(docker inspect -f "{{.State.ExitCode}}" "$cid")" == 0 ]]
echo "Saving $image locally..."
# Load Ubuntu's device library before Vivado initializes its allocator.
# Otherwise launch_runs can abort in libudev during host enumeration.
docker commit --change 'CMD ["/bin/bash"]' \
    --change 'ENV LD_PRELOAD=/lib/x86_64-linux-gnu/libudev.so.1' "$cid" "$image"
docker run --rm --platform linux/amd64 "$image" vivado -version
