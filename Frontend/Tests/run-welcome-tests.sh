#!/bin/bash
# Test des Willkommensbildschirms (WelcomeRules), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/welcome-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC/Views/Welcome/WelcomeRules.swift" "$SRC/Views/Welcome/SetupRules.swift" "$SRC/App/LaunchRise.swift" "$FRONTEND/Tests/WelcomeTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
