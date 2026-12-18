#!/bin/bash
# Test der echten Anbindung (ESP32Client, LiveConnection, DeviceEndpoint, ReconnectPolicy, TokenStore)
# gegen einen Fake-ESP32 auf dem Loopback-Interface (NWListener), ohne Test-Target und ohne Gerät.
# Bonjour (NWBrowser) und die Rückfrage zum lokalen Netzwerk sind hier NICHT prüfbar.
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/network-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift \
  "$FRONTEND/Tests/NetworkTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
