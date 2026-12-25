#!/bin/bash
# Test der Verlaufs-Aufbereitung (LTTB, Segmente, Lücken) ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/history-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC"/Views/History/{HistorySeries,HistoryBars,HistoryModel,SimpleHistoryRules}.swift \
  "$SRC"/Views/Care/{CareRules,AutoDosingRules}.swift "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$SRC"/Views/Home/{HomeRules,PhRules,ValueRules}.swift "$SRC/Views/Climate/ClimateRules.swift" "$FRONTEND/Tests/Support/ScriptedDeviceClient.swift" \
  "$FRONTEND/Tests/HistoryTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
