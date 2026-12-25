#!/bin/bash
# Builds the Rust bridge for the platform Xcode is building. Runs as a build phase.
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"

case "${PLATFORM_NAME:?Run this from Xcode}" in
  iphoneos) target=aarch64-apple-ios ;;
  iphonesimulator) target=aarch64-apple-ios-sim ;;
  *) echo "error: no Rust target for $PLATFORM_NAME" >&2; exit 1 ;;
esac

if ! command -v cargo >/dev/null; then
  echo "error: Rust is missing. Install it from https://rustup.rs" >&2
  exit 1
fi
if command -v rustup >/dev/null && ! grep -qx "$target" <<<"$(rustup target list --installed)"; then
  echo "error: run: rustup target add $target" >&2
  exit 1
fi

# Always optimized: key derivation is too slow in a debug build. Xcode's SDKROOT
# would make build scripts, which run on the Mac, link against the iOS SDK.
env -u SDKROOT cargo build --release --locked \
  --manifest-path "$SRCROOT/bridge/Cargo.toml" --target "$target"

mkdir -p "$BUILT_PRODUCTS_DIR"
cp "$SRCROOT/bridge/target/$target/release/libdenote_ios_bridge.a" "$BUILT_PRODUCTS_DIR/"
