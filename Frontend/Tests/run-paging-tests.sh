#!/bin/bash
# Test der Einrast-Zielberechnung der Startseite (PagingRules, Befund F13), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/paging-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC/Views/Home/PagingRules.swift" "$FRONTEND/Tests/PagingTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
