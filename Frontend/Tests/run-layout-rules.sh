#!/bin/bash
# Regeln „Knöpfe ohne Sprung“ (H11a): Layout und Scrollposition dürfen sich beim Drücken nicht verändern.
# 1) Keine Rückmeldekarte im Scrollinhalt (Overlay: `feedbackOverlay`), 2) keine bedingte ScrollView/Form/List,
# 3) `.id(` an Containern nur an den zwei bekannten, geprüften Stellen.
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

check ".id( nur in ContentView (Mac-Seitenwechsel) und WelcomeView (Seitenwechsel)" \
  "$(grep -rn '\.id(' "$VIEWS" --include=*.swift | grep -vE 'ContentView.swift|Welcome/WelcomeView.swift')"

check "Seitenwechsel-Knöpfe der Startseite nur über StageNavigator (kein zweiter Einrast-Mechanismus)" \
  "$(grep -rnE 'setContentOffset|scrollTo\(' "$VIEWS/Views/Home" --include=*.swift | grep -vE 'StageScroller.swift')"

exit $fail
