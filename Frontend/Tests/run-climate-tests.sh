#!/bin/bash
# Test von ClimateRules (API v1.4), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/climate-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Climate/ClimateRules.swift" "$FRONTEND/Tests/ClimateTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
