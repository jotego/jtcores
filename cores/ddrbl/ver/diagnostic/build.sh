#!/bin/bash
set -euo pipefail

main() {
    cd "$(dirname "$0")"
    mkdir -p build
    cp a6.s build/
    cd build
    asl -L -cpu 6809 a6.s
    p2bin a6.p a6.bin -l 255
    test "$(stat -c %s a6.bin)" = 32768
    cmp <(dd if=a6.bin bs=1024 skip=30 count=1 status=none) <(head -c 1024 /dev/zero | tr '\000' '\377')
    cat a6.bin a6.bin > ddrbl-a6-64k.bin
    sha256sum ddrbl-a6-64k.bin
}

main "$@"
