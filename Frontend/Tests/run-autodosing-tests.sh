#!/bin/bash
# Test der automatischen Düngung (API v1.2): Regel (AutoDosingPlan), Regelkreis im Mock und Klartext (AutoDosingRules),
# ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/autodosing-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" \
  "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$FRONTEND/Tests/AutoDosingTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT" "$FRONTEND/Fixtures"
