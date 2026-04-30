#!/usr/bin/env sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)

if [ "$(uname -s)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ]; then
  if [ -z "${CARGO:-}" ] && [ -x /opt/homebrew/bin/cargo ]; then
    CARGO=/opt/homebrew/bin/cargo
  fi

  if [ -z "${RUSTC:-}" ] && [ -x /opt/homebrew/bin/rustc ]; then
    RUSTC=/opt/homebrew/bin/rustc
    export RUSTC
  fi
fi

CARGO=${CARGO:-cargo}
TARGET_DIR=${CARGO_TARGET_DIR:-"$ROOT_DIR/native/h26x_nif/target-$(uname -s)-$(uname -m)"}
TMP_DIR=${TMP_DIR:-/tmp}
export CARGO_TARGET_DIR="$TARGET_DIR"
export TMPDIR="$TMP_DIR"

mkdir -p "$TMPDIR"

"$CARGO" build --release --manifest-path "$ROOT_DIR/native/h26x_nif/Cargo.toml"

case "$(uname -s)" in
  Darwin) LIB_EXT=dylib ;;
  *) LIB_EXT=so ;;
esac

SOURCE_LIB="$TARGET_DIR/release/libh26x_nif.$LIB_EXT"
DEST_DIR="$ROOT_DIR/priv/native"
DEST_LIB="$DEST_DIR/h26x_nif.so"

mkdir -p "$DEST_DIR"
cp "$SOURCE_LIB" "$DEST_LIB"

printf 'Built %s\n' "$DEST_LIB"
file "$DEST_LIB" || true
