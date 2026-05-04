#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -z "${CARGO:-}" && -x "${HOME:-}/.cargo/bin/cargo" ]]; then
  CARGO="${HOME}/.cargo/bin/cargo"
fi

if [[ -z "${RUSTC:-}" && -x "${HOME:-}/.cargo/bin/rustc" ]]; then
  RUSTC="${HOME}/.cargo/bin/rustc"
  export RUSTC
fi

if [[ "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" ]]; then
  if [[ -z "${CARGO:-}" && -x /opt/homebrew/bin/cargo ]]; then
    CARGO=/opt/homebrew/bin/cargo
  fi

  if [[ -z "${RUSTC:-}" && -x /opt/homebrew/bin/rustc ]]; then
    RUSTC=/opt/homebrew/bin/rustc
    export RUSTC
  fi

  if [[ -z "${PKG_CONFIG:-}" && -x /opt/homebrew/bin/pkg-config ]]; then
    PKG_CONFIG=/opt/homebrew/bin/pkg-config
    export PKG_CONFIG
  fi

  if [[ -d /opt/homebrew/lib/pkgconfig ]]; then
    PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
    export PKG_CONFIG_PATH
  fi
fi

if [[ "$(uname -s)" == "Linux" && -z "${LIBCLANG_PATH:-}" ]]; then
  for clang_dir in /usr/lib/llvm-*/lib; do
    if [[ -e "$clang_dir/libclang.so" || -e "$clang_dir/libclang.so.1" ]]; then
      LIBCLANG_PATH="$clang_dir"
      export LIBCLANG_PATH
      break
    fi
  done
fi

CARGO_BIN="${CARGO:-cargo}"
TARGET_DIR="${CARGO_TARGET_DIR:-"$ROOT/native/sesame_dvr_native/target-$(uname -s)-$(uname -m)"}"
export CARGO_TARGET_DIR="$TARGET_DIR"
TMP_DIR="${TMP_DIR:-/tmp}"
export TMPDIR="$TMP_DIR"

mkdir -p "$TMP_DIR"

mkdir -p "$ROOT/priv/native"
"$CARGO_BIN" build --release --manifest-path "$ROOT/native/sesame_dvr_native/Cargo.toml"

case "$(uname -s)" in
  Darwin)
    LIB_NAME="libsesame_dvr_native.dylib"
    ;;
  MINGW*|MSYS*|CYGWIN*)
    LIB_NAME="sesame_dvr_native.dll"
    ;;
  *)
    LIB_NAME="libsesame_dvr_native.so"
    ;;
esac

cp "$TARGET_DIR/release/$LIB_NAME" \
  "$ROOT/priv/native/sesame_dvr_native.so"

echo "Built $ROOT/priv/native/sesame_dvr_native.so"
file "$ROOT/priv/native/sesame_dvr_native.so" || true
