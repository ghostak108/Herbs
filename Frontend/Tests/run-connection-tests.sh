#!/bin/bash
# Test des Verbindungsablaufs (ConnectionManager, AppState, Entwurf der Einstellungen) mit der einstellbaren
# Attrappe `Support/ScriptedDeviceClient.swift`: ohne Netzwerk, ohne Gerät, ohne Test-Target.
# Suche (Bonjour) und iOS-Rückfrage sind hier NICHT prüfbar; REST und WebSocket prüft run-network-tests.sh.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/connection-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/Views/Messages/MessagesRules.swift" "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/Events/EventRules.swift" "$SRC"/Views/History/{SimpleHistoryRules,HistorySeries}.swift "$SRC"/App/{AppMode,AppSection,AppState,ConnectionRules,ConnectionManager}.swift \
  "$SRC"/Views/Control/{ControlRules,ControlModel}.swift "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" \
  "$SRC"/Views/Home/{HomeRules,PhRules,ValueRules}.swift "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$SRC"/Views/Settings/{SettingsMenu,SettingsRules,ThresholdRules,SettingsModel}.swift \
  "$FRONTEND/Tests/Support/ScriptedDeviceClient.swift" "$FRONTEND/Tests/ConnectionTests/main.swift" \
  2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
