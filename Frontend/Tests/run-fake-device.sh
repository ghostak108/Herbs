#!/bin/bash
# Startet das Fake-Gerät aus den Netzwerktests im WLAN, um die App am echten iPhone zu testen (kein Test, beendet sich
# mit „q“). Fragt macOS nach eingehenden Verbindungen: erlauben. Aufruf: ./run-fake-device.sh [Port, Standard 8080]
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)/fake-device"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$FRONTEND/Tests/Support/FakeDevice.swift" "$FRONTEND/Tests/FakeDevice/main.swift"

exec "$OUT" "$FRONTEND/Fixtures" "${1:-8080}"
