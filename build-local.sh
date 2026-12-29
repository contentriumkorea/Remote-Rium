#!/bin/bash
# Explicit rebuild entry point. Never invoked on application launch.
# Only the final app and exe are copied to the chosen output directory.
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-..}"
test -d "$destination" || { echo "출력할 폴더를 지정하세요." >&2; exit 2; }
target="$(cd "$destination" && pwd -P)"
for n in "Remote Rium.app" "Remote Rium.exe";do
  if [ -e "$target/$n" ] || [ -L "$target/$n" ];then
    echo "기존 실행 파일이 있습니다. 비어 있는 새 출력 경로를 지정하세요." >&2
    exit 2
  fi
done
for name in swift swiftc lipo iconutil codesign python3 curl shasum;do
  command -v "$name" >/dev/null || { echo "$name 도구가 필요합니다." >&2; exit 2; }
done
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64)
    arch=aarch64-apple-darwin
    checksum=217d1f3386b158fa54c14e234bf59b060abfb955d511e2603e94ace0467796f8 ;;
  Darwin-x86_64)
    arch=x86_64-apple-darwin
    checksum=f97e49b1b02ec47930267463c8f1167971e1cef8b664ef98eabb891cdd420d40 ;;
  *) echo "macOS 빌드 전용입니다." >&2;exit 2 ;;
esac
if [ -n "${DOTNET_ROOT:-}" ] && [ -x "$DOTNET_ROOT/dotnet" ];then
  export PATH="$DOTNET_ROOT:$PATH"
elif ! command -v dotnet >/dev/null && [ -x "$HOME/.local/share/craft-tools/dotnet/dotnet" ];then
  export DOTNET_ROOT="$HOME/.local/share/craft-tools/dotnet"
  export PATH="$DOTNET_ROOT:$PATH"
fi
command -v dotnet >/dev/null || { echo ".NET 10 SDK가 필요합니다. DOTNET_ROOT를 확인하세요." >&2;exit 2; }
work="$(mktemp -d "${TMPDIR:-/tmp}/rr-local.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export RUSTUP_HOME="$work/rustup" CARGO_HOME="$work/cargo"
export DOTNET_CLI_HOME="$work/dotnet-home" DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE=1 NUGET_PACKAGES="$work/nuget" NUGET_HTTP_CACHE_PATH="$work/http"
unset RUSTUP_TOOLCHAIN
dotnet --version
url="https://static.rust-lang.org/rustup/archive/1.29.4/$arch/rustup-init"
curl --proto '=https' --proto-redir '=https' --retry 2 --max-time 120 -fsSL "$url" -o "$work/rustup-init"
( cd "$work"; printf '%s  rustup-init\n' "$checksum" | shasum -a 256 --check - )
chmod 700 "$work/rustup-init"
"$work/rustup-init" --no-modify-path --default-toolchain 1.101.0 --profile minimal -y
export PATH="$CARGO_HOME/bin:$PATH"
rustup target add aarch64-apple-darwin x86_64-apple-darwin x86_64-pc-windows-msvc
rustc --version
Tests/run-core.sh
Tests/run-app.sh "$work"
./build-mac.sh "$work/Remote Rium.app"
./build-windows.sh "$work/Remote Rium.exe"
test ! -e "$target/Remote Rium.app" && test ! -e "$target/Remote Rium.exe" || exit 2
ditto --noextattr "$work/Remote Rium.app" "$target/Remote Rium.app"
codesign --verify --strict --deep "$target/Remote Rium.app"
cp -n "$work/Remote Rium.exe" "$target/Remote Rium.exe"
cmp "$work/Remote Rium.exe" "$target/Remote Rium.exe"
shasum -a 256 "$target/Remote Rium.app/Contents/MacOS/RemoteRium" "$target/Remote Rium.exe"
