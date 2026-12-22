#!/bin/bash
# Test des Verbindungsablaufs (ConnectionManager, AppState, Entwurf der Einstellungen) mit der einstellbaren
# Attrappe `Support/ScriptedDeviceClient.swift`: ohne Netzwerk, ohne Gerät, ohne Test-Target.
# Suche (Bonjour) und iOS-Rückfrage sind hier NICHT prüfbar; REST und WebSocket prüft run-network-tests.sh.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/connection-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC"/App/{AppMode,AppState,ConnectionRules,ConnectionManager}.swift \
  "$SRC"/Views/Control/{ControlRules,ControlModel}.swift "$SRC/Views/Care/CareRules.swift" \
  "$SRC"/Views/Home/{HomeRules,PhRules}.swift "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$SRC"/Views/Settings/{SettingsMenu,SettingsRules,ThresholdRules,SettingsModel}.swift \
  "$FRONTEND/Tests/Support/ScriptedDeviceClient.swift" "$FRONTEND/Tests/ConnectionTests/main.swift" \
  2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
