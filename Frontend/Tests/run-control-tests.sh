#!/bin/bash
# Test der Steuerung (ControlRules, ControlModel) gegen den Mock, ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/control-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/App/AppState.swift" \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Control/ControlModel.swift" \
  "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$FRONTEND/Tests/ControlTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
