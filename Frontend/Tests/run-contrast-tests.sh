#!/bin/bash
# Kontrasttest der Designfarben (Colorsets im Asset-Katalog), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
ASSETS="$FRONTEND/HydroApp/HydroApp/Assets.xcassets"
OUT="$(mktemp -d)/contrast-tests"

swiftc -swift-version 5 -o "$OUT" "$FRONTEND/Tests/ContrastTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$ASSETS"
