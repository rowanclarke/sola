#!/usr/bin/env bash
# Build the renderer for the browser.
#
# Output lands in ../web/pkg, which `flutter build web` copies verbatim, so the
# module is served alongside the app at <base href>pkg/.
#
# The wasm-bindgen CLI must match the wasm-bindgen crate version exactly; a
# mismatch fails with an opaque error about schema versions.
set -euo pipefail

cd "$(dirname "$0")"
OUT="../web/pkg"

cargo build --lib --release --target wasm32-unknown-unknown
wasm-bindgen \
  --target web \
  --out-dir "$OUT" \
  --out-name sola_rust \
  --no-typescript \
  target/wasm32-unknown-unknown/release/rust.wasm

echo "built $OUT/sola_rust_bg.wasm ($(du -h "$OUT/sola_rust_bg.wasm" | cut -f1))"
