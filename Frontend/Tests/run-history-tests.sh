#!/bin/bash
# Test der Verlaufs-Aufbereitung (LTTB, Segmente, Lücken) ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/history-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/Views/History/HistorySeries.swift" \
  "$FRONTEND/Tests/HistoryTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
