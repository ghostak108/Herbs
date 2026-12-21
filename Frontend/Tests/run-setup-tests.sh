#!/bin/bash
# Test der Einrichtung (SetupRules), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/setup-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC/Views/Welcome/SetupRules.swift" "$FRONTEND/Tests/SetupTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
