#!/bin/bash
# Test der Klartext-Ableitung für das einfache Startbild (HomeRules), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/home-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" "$SRC/Views/History/SimpleHistoryRules.swift" "$SRC/Views/History/HistorySeries.swift" \
  "$FRONTEND/Tests/HomeTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
