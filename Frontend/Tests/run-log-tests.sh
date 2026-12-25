#!/bin/bash
# Nachweis: Das Protokoll der App (`AppLog`) enthält weder Token noch PIN noch Adresse noch Gerätekennung.
# Echte Kopplung und Verbindung gegen das Fake-Gerät auf diesem Mac, auch mit Fehlern, die solche Werte im Text tragen.
# Danach liest der Test das Systemprotokoll seines eigenen Prozesses zurück und sucht darin.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/log-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/Views/Messages/MessagesRules.swift" "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/Events/EventRules.swift" "$SRC"/Views/History/{SimpleHistoryRules,HistorySeries}.swift "$SRC"/App/{AppMode,AppSection,AppState,ConnectionRules,ConnectionManager}.swift \
  "$SRC"/Views/Control/{ControlRules,ControlModel}.swift "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" \
  "$SRC"/Views/Home/{HomeRules,PhRules,ValueRules}.swift "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$FRONTEND/Tests/Support/FakeDevice.swift" "$FRONTEND/Tests/LogTests/main.swift" \
  2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
