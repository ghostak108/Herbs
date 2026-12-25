#!/bin/bash
# Test der Ereignisdarstellung (EventRules), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/event-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Events/EventRules.swift" \
  "$FRONTEND/Tests/EventTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
