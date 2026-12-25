#!/bin/bash
# Test der Benachrichtigungs-Logik (NotificationRules: Auslöser, Entprellung, Ausschlüsse, Berechtigung), ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/notification-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/App/{AppMode,AppSection}.swift "$SRC/Views/Events/EventRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" "$SRC/Views/History/SimpleHistoryRules.swift" "$SRC/Views/History/HistorySeries.swift" \
  "$SRC/Views/Messages/MessageRules.swift" "$SRC/Views/Messages/MessagesRules.swift" "$SRC/Views/Notifications/NotificationRules.swift" "$SRC/Views/Notifications/NotificationCoordinator.swift" \
  "$FRONTEND/Tests/NotificationTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"
