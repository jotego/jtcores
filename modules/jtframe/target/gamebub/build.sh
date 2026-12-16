#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")"
command -v vivado >/dev/null || { echo "Add Vivado to PATH first" >&2; exit 1; }
./mill root.buildCore --target gamebub_rev4
name=JTCore-gamebub_rev4
dest="${1:-.}/cores/JTFRAME.GNG"
mkdir -p "$dest"
cp "build/$name/$name.bit" metadata/*.json "$dest/"
echo "Game Bub package in $dest"
