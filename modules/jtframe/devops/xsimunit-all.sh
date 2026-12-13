#!/bin/bash

ARGS=("$@")
set --

git config --global --add safe.directory '*'
export JTROOT=/jtcores
cd "$JTROOT" || exit 1
export JTFRAME="$JTROOT/modules/jtframe"

if ! command -v parallel > /dev/null; then
    apt-get update --quiet --quiet
    apt-get install --yes --quiet --quiet parallel > /dev/null
fi

source "$JTFRAME/bin/setprj.sh" > /dev/null
simunit-all.sh "${ARGS[@]}"
