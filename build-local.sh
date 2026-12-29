#!/bin/bash
# Installation media only. Refuse to replace existing deliverables.
set -euo pipefail
base=$(cd "$(dirname "$0")" && pwd -P)
if [ "$#" -ne 1 ] || [ ! -d "$1" ]; then
  echo '빌드 결과를 받을 빈 폴더를 지정하세요. 예시 ./build-local.sh "$output"' >&2
  exit 2
fi
exec python3 -B "$base/BuildTools.py" build "$1"
