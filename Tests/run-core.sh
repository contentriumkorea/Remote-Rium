#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d "${TMPDIR:-/tmp}/rrcore.XXXXXX")
trap 'rm -rf -- "$out"' EXIT
rustc --edition 2024 -D warnings --test -O Core/rium.rs -o "$out/rt"
"$out/rt"
Core/build.sh "$(uname -m)" "$out/librium.a"
swiftc -swift-version 5 -parse-as-library -warnings-as-errors -import-objc-header Core/Rium.h macOS/Network.swift macOS/Input.swift macOS/Startup.swift Tests/Core.swift "$out/librium.a" -o "$out/st"
"$out/st" Tests/inventory.json
swiftc -swift-version 5 -parse-as-library -warnings-as-errors -import-objc-header Core/Rium.h macOS/Update.swift Tests/ReleaseChecks.swift "$out/librium.a" -o "$out/updates"
"$out/updates" "$out"
if command -v dotnet >/dev/null; then
  dotnet build Tests/WindowsCore.csproj --artifacts-path "$out/dotnet" -c Release -o "$out/app" -v quiet
  rustc --edition 2024 -C panic=abort -C lto=fat -O -l System --crate-type cdylib Core/rium.rs -o "$out/app/librium.dylib"
  dotnet "$out/app/WindowsCore.dll" Tests/inventory.json
  dotnet "$out/app/WindowsCore.dll" --check-release "$out"
  swiftc -swift-version 5 -D RIUM_TESTWIRE -warnings-as-errors -parse-as-library -import-objc-header Core/Rium.h \
    macOS/{Network,Wire,Browser,MobileServe,Input,Peer,Desktop,Motion,SystemAudio,Korean}.swift Tests/Interop.swift Tests/Admission.swift Tests/Video.swift "$out/librium.a" -o "$out/inter"
  python3 Tests/KeyboardMatrix.py "$out/inter" "$out/app/WindowsCore.dll"
  swiftc -swift-version 5 -parse-as-library -warnings-as-errors Tests/MobileWebKit.swift -o "$out/phone"
  swiftc -swift-version 5 -parse-as-library -warnings-as-errors Tests/Motion.swift -o "$out/motion"
  python3 Tests/Interop.py "$out/inter" "$out/app/WindowsCore.dll" "$out/fixture.jpg" "$out/phone"
  "$out/motion" "$out"
  if command -v chromium >/dev/null && command -v node >/dev/null; then
    node Tests/Chromium.mjs "$out/app/WindowsCore.dll" "$out"
    node Tests/Mobile.mjs "$out/inter" "$out/app/WindowsCore.dll" "$out"
  else
    echo "SKIP Headless Chromium or Node missing"
  fi
else
  echo "SKIP .NET SDK missing"
fi
