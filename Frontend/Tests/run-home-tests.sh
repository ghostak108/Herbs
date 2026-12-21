#!/bin/bash
# Test der Klartext-Ableitung für das einfache Startbild (HomeRules), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/home-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/History/SimpleHistoryRules.swift" "$SRC/Views/History/HistorySeries.swift" \
  "$FRONTEND/Tests/HomeTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
