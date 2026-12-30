#!/bin/bash
# Regeln „Knöpfe ohne Sprung“ (H11a): Layout und Scrollposition dürfen sich beim Drücken nicht verändern.
# 1) Keine Rückmeldekarte im Scrollinhalt (Overlay: `feedbackOverlay`), 2) keine bedingte ScrollView/Form/List,
# 3) kein `.id(` an Ansichten.
# Dazu Quelltext-Regeln zu Haptik und Nebenläufigkeit (C42).
set -uo pipefail

VIEWS="$(cd "$(dirname "$0")/.." && pwd)/HydroApp/HydroApp"
fail=0
check() { # Beschreibung, Treffer
  if [ -n "$2" ]; then echo "FEHLER: $1"; echo "$2"; fail=1; else echo "ok: $1"; fi
}

check "keine Rückmeldekarte im Scrollinhalt (feedbackOverlay nutzen)" \
  "$(grep -rnE 'if let [a-z]+ = (model|self\.model)(\.control)?\.feedback' "$VIEWS/Views" --include=*.swift | grep -v 'Shared/Design/FeedbackOverlay.swift')"

check "keine bedingte ScrollView/Form/List (Inhalt wechseln, Container bleibt)" \
  "$(find "$VIEWS" -name '*.swift' -print0 | xargs -0 perl -0ne 'while (/\b(?:if|else)\b[^\n{]*\{\s*\n\s*(?:return\s+)?(?:ScrollView|List)\b/g) { print "$ARGV: bedingte ScrollView/List\n" }')"

check "kein .id( an Ansichten (baut sie neu, ungesicherte Entwürfe gehen verloren, C51)" \
  "$(grep -rn '\.id(' "$VIEWS" --include=*.swift)"

check "Seitenwechsel-Knöpfe der Startseite nur über StageNavigator (kein zweiter Einrast-Mechanismus)" \
  "$(grep -rnE 'setContentOffset|scrollTo\(' "$VIEWS/Views/Home" --include=*.swift | grep -vE 'StageScroller.swift')"

# 200 % (C77): `callout` und kleiner erreichen sie bei accessibility2, Fließtext (`body`, `headline`) erst bei accessibility3.
check "Schriftgrenze unter accessibility2 nur mit Begründung „Ausnahme 200 %:“ in der Zeile" \
  "$(grep -rnE 'dynamicTypeSize\(\.\.\..*(x*[lL]arge|medium|x*[sS]mall|accessibility1)\b' "$VIEWS" --include=*.swift | grep -v 'Ausnahme 200 %:')"

check "Haptik nur über Haptics.swift (sonst gilt der Schalter „Haptik“ nicht)" \
  "$(grep -rnE 'sensoryFeedback|FeedbackGenerator|CHHapticEngine' "$VIEWS" --include=*.swift | grep -v 'Shared/Design/Haptics.swift')"

check "ESP32Client dekodiert nur im Hintergrund (APICoding.decodeInBackground)" \
  "$(grep -nE 'JSONDecoder|\.decoder\(\)' "$VIEWS/Client/ESP32Client.swift")"

check "Protokoll nur über AppLog (feste Texte, sonst könnten Token, PIN oder Adresse hineingeraten)" \
  "$(grep -rnE '\b(Logger|OSLog|os_log|NSLog|print|debugPrint|dump)\(' "$VIEWS" --include=*.swift | grep -v 'Client/AppLog.swift')"
check "AppLog nimmt nur feste Texte (StaticString)" \
  "$(grep -nE 'static func (note|problem)\(' "$VIEWS/Client/AppLog.swift" | grep -v '_ text: StaticString')"

TESTS="$(cd "$(dirname "$0")" && pwd)"
check "alle Testskripte übersetzen mit Support/swift-flags.sh" \
  "$(grep -nE '^ *(xcrun )?swiftc ' "$TESTS"/run-*.sh | grep -vF 'swiftc "${SWIFT_FLAGS[@]}"')"

PROJECT="$TESTS/../HydroApp/HydroApp.xcodeproj/project.xcproj"
missing=""
for setting in '"SWIFT_APPROACHABLE_CONCURRENCY": "YES"' '"SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor"' \
               '"SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY": "YES"' '"SWIFT_VERSION": "5.0"'; do
  grep -qF "$setting" "$PROJECT" || missing="$missing$setting fehlt im Projekt, swift-flags.sh anpassen"$'\n'
done
check "Projekt-Einstellungen passen zu Support/swift-flags.sh" "$missing"

exit $fail
