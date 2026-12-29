#!/bin/bash
set -eu
cd "$(dirname "$0")"
target="$1"
output="$2"
options=(--edition 2024 -D warnings -O -C panic=abort -C lto=fat -C codegen-units=1)
case "$target" in
  arm64|aarch64-apple-darwin) triple=aarch64-apple-darwin ;;
  x86_64|x86_64-apple-darwin) triple=x86_64-apple-darwin ;;
  win-x64|x86_64-pc-windows-msvc)
    triple=x86_64-pc-windows-msvc
    tools="$(rustc --print sysroot)/lib/rustlib/$(rustc -vV | sed -n 's/^host: //p')/bin"
    exec rustc "${options[@]}" --target "$triple" -C linker="$tools/rust-lld" -C link-arg=/NOENTRY -C link-arg=/NODEFAULTLIB -C link-arg=/Brepro -C link-arg=/DEBUG:NONE --crate-type cdylib rium.rs -o "$output"
    ;;
  *) echo "지원하지 않는 대상 $target" >&2; exit 2 ;;
esac
MACOSX_DEPLOYMENT_TARGET=13.0 rustc "${options[@]}" --target "$triple" --crate-type staticlib rium.rs -o "$output"
