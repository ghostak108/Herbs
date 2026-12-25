#!/bin/bash
# Test der einfachen Pflege-Ansicht (CareRules), der Meldungen (MessageRules) und der Zusätze in ControlModel
# gegen den Mock, ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/care-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Care/AutoDosingRules.swift" "$SRC"/Client/*.swift "$SRC/App/AppState.swift" \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Control/ControlModel.swift" \
  "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/History/SimpleHistoryRules.swift" "$SRC/Views/History/HistorySeries.swift" \
  "$SRC/Views/Events/EventRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" \
  "$FRONTEND/Tests/CareTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
