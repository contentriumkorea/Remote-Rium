#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${1:?재배포 전용 임시 .app 경로를 지정하세요. 설치본은 build-local.sh로 만드세요.}"
if [ -e "$out" ] || [ -L "$out" ]; then
  echo "기존 파일 보존을 위해 새 출력 경로가 필요합니다. $out" >&2
  exit 2
fi
tmp=$(mktemp -d "${TMPDIR:-/tmp}/rrbuild.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
bundle="$tmp/Remote Rium.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$tmp/App.iconset"
cp macOS/Info.plist "$bundle/Contents/"
cp Web/{Home.html,Mobile.html,Connection.jpg,Lab.html,Viewer.html,Bridge.js,Gesture.js} "$bundle/Contents/Resources/"
plutil -lint "$bundle/Contents/Info.plist"
swift Icon.swift "$tmp/App.iconset"
iconutil -c icns "$tmp/App.iconset" -o "$bundle/Contents/Resources/RemoteRium.icns"
bin="$bundle/Contents/MacOS/RemoteRium"
if [ "${RR_TEST:-0}" = 1 ]; then
  Core/build.sh "$(uname -m)" "$tmp/librium.a"
  swiftc -swift-version 5 -D TESTING -warnings-as-errors -target "$(uname -m)-apple-macos13.0" -import-objc-header Core/Rium.h macOS/*.swift Tests/Harness.swift "$tmp/librium.a" -o "$bin"
else
  for arch in arm64 x86_64; do
    Core/build.sh "$arch" "$tmp/librium-$arch.a"
    # Avoid embedding the random temporary archive path in the release debug map.
    swiftc -swift-version 5 -warnings-as-errors -target "$arch-apple-macos13.0" -O -whole-module-optimization -Xlinker -S -import-objc-header Core/Rium.h macOS/*.swift "$tmp/librium-$arch.a" -o "$tmp/$arch"
  done
  lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$bin"
fi
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --deep "$bundle"
test ! -e "$out" && ditto --noextattr "$bundle" "$out"
codesign --verify --strict --deep "$out"
file "$out/Contents/MacOS/RemoteRium"
