#!/bin/bash
# Test des Widgets (C83): Altersregel, Texte, Schnappschuss, Schreibregel. Ohne WidgetKit und ohne Test-Target.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/widget-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC"/Widget/{WidgetSnapshot,WidgetSummary}.swift "$SRC/Views/Messages/MessagesRules.swift" "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/Events/EventRules.swift" "$SRC"/Views/History/{SimpleHistoryRules,HistorySeries}.swift \
  "$SRC"/App/{AppMode,AppSection,AppState,ConnectionRules,ConnectionManager}.swift \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" \
  "$SRC"/Views/Home/{HomeRules,PhRules,ValueRules}.swift "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$FRONTEND/Tests/WidgetTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures" "$FRONTEND/HydroApp"
