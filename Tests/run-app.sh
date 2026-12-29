#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
DEST="${1:-$(mktemp -d)}"
echo "$DEST"
test -d "$DEST"
name="$DEST/QA-$RANDOM.app"
RR_TEST=1 ./build-mac.sh "$name" >"$DEST/compile.log"
"$name/Contents/MacOS/RemoteRium" "$DEST"
