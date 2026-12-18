#!/bin/bash
# Test der Einstellungen (SettingsRules, SettingsModel, CalibrationModel, SettingsCache) gegen den Mock,
# ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/settings-tests"

swiftc -swift-version 5 -default-isolation MainActor -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/App/AppState.swift" \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Control/ControlModel.swift" \
  "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$SRC"/Views/Settings/SettingsRules.swift "$SRC"/Views/Settings/ThresholdRules.swift "$SRC"/Views/Settings/SettingsModel.swift "$SRC"/Views/Settings/CalibrationModel.swift \
  "$FRONTEND/Tests/SettingsTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

"$OUT"

# Tastatur „Fertig“ (Schritt 13c): Jede Datei mit Eingabefeld (TextField/SecureField/TextEditor) trägt
# `.keyboardDoneButton()`, und zwar einmal je `Form {`/`ScrollView {`-Container mit Feldern.
# Der Modifier selbst und die Bausteine liegen unter Views/Shared/Design und zählen nicht als Eingabefeld.
fails=0
while IFS= read -r file; do
  fields=$(grep -cE '\b(TextField|SecureField|TextEditor)\(' "$file" || true)
  mods=$(grep -c '\.keyboardDoneButton()' "$file" || true)
  containers=$(grep -cE '^\s*(Form|ScrollView)( \{|\()' "$file" || true)
  if [ "$mods" -lt 1 ] || [ "$mods" -lt "$containers" ]; then
    echo "FEHLER Tastatur: $file hat $fields Feld(er), aber $mods von $containers Modifier"; fails=$((fails+1))
  else
    echo "ok   Tastatur: ${file#$SRC/} ($fields Felder, $mods Modifier)"
  fi
done < <(grep -rlE '\b(TextField|SecureField|TextEditor)\(' "$SRC" --include=*.swift)
[ "$fails" -eq 0 ] || exit 1

# Entwicklermodus ab Werk aus (Schritt H12b): Jede @AppStorage-Vorgabe für den Modus ist `.standard`, und
# nur der Schalter in den Einstellungen setzt `appMode` (kein Mock-/Debug-/Reset-Code stellt ihn ungefragt um).
fails=0
while IFS= read -r line; do
  case "$line" in *"= .standard"*) ;; *) echo "FEHLER Modus: Vorgabe nicht .standard: $line"; fails=$((fails+1));; esac
done < <(grep -rhE '@AppStorage\(AppMode\.storageKey\)' "$SRC" --include=*.swift)
setters=$(grep -rlE '\bappMode\s*=[^=]' "$SRC" --include=*.swift | sed "s|$SRC/||" | sort | tr '\n' ' ')
if [ "$setters" != "Views/Settings/SettingsView.swift " ]; then
  echo "FEHLER Modus: appMode wird gesetzt in: $setters"; fails=$((fails+1))
fi
if grep -rqE 'UserDefaults.*(appMode|AppMode)|"appMode"' "$SRC" --include=*.swift --exclude=AppMode.swift; then
  echo "FEHLER Modus: appMode wird an anderer Stelle direkt in UserDefaults geschrieben"; fails=$((fails+1))
fi
[ "$fails" -eq 0 ] && echo "ok   Modus: Entwicklermodus ab Werk aus, nur der Schalter setzt ihn"
[ "$fails" -eq 0 ] || exit 1
