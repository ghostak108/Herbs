#!/bin/bash
# Test der Hilfe (HelpRules: jeder Alarm und Sperrgrund hat Hilfe, Link aus Meldungen), ohne Test-Target.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/help-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" "$SRC/Views/History/SimpleHistoryRules.swift" "$SRC/Views/History/HistorySeries.swift" \
  "$SRC"/Views/Care/{CareRules,AutoDosingRules}.swift "$SRC"/Views/Control/ControlRules.swift \
  "$SRC/Views/Events/EventRules.swift" "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/Messages/MessagesRules.swift" "$SRC/Views/Help/HelpRules.swift" \
  "$FRONTEND/Tests/HelpTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
