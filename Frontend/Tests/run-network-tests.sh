#!/bin/bash
# Test der echten Anbindung (ESP32Client, LiveConnection, DeviceEndpoint, ReconnectPolicy, TokenStore)
# gegen einen Fake-ESP32 auf dem Loopback-Interface (NWListener), ohne Test-Target und ohne Gerät.
# Bonjour (NWBrowser) und die Rückfrage zum lokalen Netzwerk sind hier NICHT prüfbar.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/network-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/App/AppState.swift" \
  "$FRONTEND/Tests/Support/FakeDevice.swift" \
  "$FRONTEND/Tests/NetworkTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures" "$SRC/App/ConnectionManager.swift"

# Quelltext-Regel (R1): der Client darf Steuerbefehle weder wiederholen noch zwischenspeichern.
if grep -nE "retry|Retry|queue|Queue|pending|replay|resend|backlog" "$SRC/Client/ESP32Client.swift" | grep -viE "retry_after|^[0-9]+:\s*//" ; then
  echo "FEHLER: ESP32Client enthält Wiederhol- oder Warteschlangen-Begriffe (Steuerbefehle dürfen nie nachgeholt werden)"; exit 1
fi
echo "Quelltext-Regel: ESP32Client ohne Wiederholung/Warteschlange ok"
