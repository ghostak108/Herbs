#!/bin/bash
# Decode-Test ohne Test-Target (project.xcproj bleibt unverändert):
# kompiliert Models/ + Client/ der App zusammen mit Tests/DecodeTests/main.swift per swiftc
# und prüft Fixtures sowie das Verhalten des MockDeviceClient.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/decode-tests"

# Gleiche Vorgaben wie das Xcode-Projekt: Swift 5-Modus, Standard-Isolation MainActor.
source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$FRONTEND/Tests/DecodeTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
