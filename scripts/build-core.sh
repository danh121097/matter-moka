#!/usr/bin/env bash
# Builds the Rust core and writes its Swift side. Does nothing when neither has changed.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
OUT="Generated"
LIB="$OUT/libchat_bridge.a"
SWIFT="Sources/Core/ChatBridge/ChatBridge.swift"
if [[ -f "$LIB" && -f "$SWIFT" ]] && [[ -z "$(find rust/crates rust/Cargo.toml rust/Cargo.lock -newer "$LIB" -type f \( -name '*.rs' -o -name '*.toml' -o -name '*.lock' -o -name '*.sql' -o -name '*.tsv' \) -print -quit)" ]]; then
  exit 0
fi
export MACOSX_DEPLOYMENT_TARGET=26.0
(cd rust && cargo build --release -p chat-bridge --lib --bin uniffi-bindgen)
mkdir -p "$OUT" Sources/Core/ChatBridge Sources/Core/ChatBridgeFFI/include
bindings="$(mktemp -d "${TMPDIR:-/tmp}/matter-moka.XXXXXX")"
(cd rust && ./target/release/uniffi-bindgen generate --library target/release/libchat_bridge.a --language swift --out-dir "$bindings")
cp "$bindings"/*.swift "$SWIFT"
cp "$bindings"/*FFI.h Sources/Core/ChatBridgeFFI/include/chat_bridgeFFI.h
printf 'module chat_bridgeFFI {\n    header "chat_bridgeFFI.h"\n    export *\n}\n' > Sources/Core/ChatBridgeFFI/include/module.modulemap
printf '// The Rust library is linked in; see scripts/build-core.sh.\n' > Sources/Core/ChatBridgeFFI/empty.c
cp rust/target/release/libchat_bridge.a "$LIB"
