#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
LIBS=$(CDPATH= cd -- "$ROOT/.." && pwd)
mkdir -p "$ROOT/build"
hw-odin test "$ROOT" -collection:devlog="$LIBS/hw_odin_devlog" -out:"$ROOT/build/tests" -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true -define:ODIN_TEST_THREADS=1 "$@"
