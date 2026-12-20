#!/usr/bin/env bash
# Install the pinned Linux suite for this user and print its bin directory.
set -euo pipefail

main() {
    local release=2026-12-19 digest arch
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/jtframe" dest
    case "$(uname -sm)" in
        'Linux x86_64'|'Linux amd64')
            arch=x64
            digest=51d4d46f5133e8a0d970cf363b96698843fd8a9d3c774e5f0a26f07f98221d00
            ;;
        'Linux aarch64'|'Linux arm64')
            arch=arm64
            digest=f01eaee4dc88f0b4a0846b82822d3e832c4c239eec6e04583974199efa93dd02
            ;;
        *) echo 'Use a native installation of sby, yosys and bitwuzla on this platform.' >&2; return 1 ;;
    esac
    dest="$cache/oss-cad-suite-$release-$arch"
    if [[ ${1:-} == --cached ]]; then
        [[ -x "$dest/bin/sby" ]] || return 1
        printf '%s/bin\n' "$dest"
        return
    fi
    mkdir -p "$cache"
    exec 9>"$dest.lock"
    flock 9
    if [[ ! -x "$dest/bin/sby" ]]; then
        install_suite "$release" "$digest" "$cache" "$dest" "$arch"
    fi
    printf '%s/bin\n' "$dest"
}

install_suite() (
    local release=$1 digest=$2 cache=$3 dest=$4 arch=$5 tmp
    tmp=$(mktemp -d "$cache/.formal.XXXXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    local file="oss-cad-suite-linux-$arch-${release//-/}.tgz"
    curl -fsSL --retry 3 "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/$release/$file" -o "$tmp/suite.tgz"
    printf '%s  %s\n' "$digest" "$tmp/suite.tgz" | sha256sum --check --status
    tar -xzf "$tmp/suite.tgz" -C "$tmp"
    "$tmp/oss-cad-suite/bin/sby" --version >&2
    mv -T "$tmp/oss-cad-suite" "$dest"
)

main "$@"
