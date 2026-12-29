#!/bin/bash
# Cross-publish on macOS using the installed .NET 10 SDK and Rust MSVC target.
set -eu
cd "$(dirname "$0")"
out="${1:?빌드 임시 EXE 경로를 지정하세요. 설치본은 build-local.sh로 만드세요.}"
if [ -e "$out" ] || [ -L "$out" ]; then
  echo "기존 파일 보존을 위해 새 출력 경로가 필요합니다. $out" >&2
  exit 2
fi
tmp=$(mktemp -d "${TMPDIR:-/tmp}/rrwin.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/App.iconset"
swift Icon.swift "$tmp/App.iconset"
python3 Windows/icon.py "$tmp/App.iconset" "$tmp/RemoteRium.ico"
Core/build.sh win-x64 "$tmp/rium.dll"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE=1
dotnet restore Windows/RemoteRium.csproj --artifacts-path "$tmp/build" --source https://api.nuget.org/v3/index.json --locked-mode
dotnet publish Windows/RemoteRium.csproj --artifacts-path "$tmp/build" --no-restore -c Release -warnaserror \
  -p:RiumCore="$tmp/rium.dll" -p:RiumIcon="$tmp/RemoteRium.ico" -o "$tmp/app"
app="$tmp/app/Remote Rium.exe"
python3 Tests/VerifyBundle.py "$app" "$tmp/rium.dll"
test ! -e "$out" && cp -n "$app" "$out"
cmp "$app" "$out"
file "$out"
