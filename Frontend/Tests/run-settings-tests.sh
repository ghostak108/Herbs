#!/bin/bash
# Test der Einstellungen (SettingsRules, SettingsModel, CalibrationModel, SettingsCache) gegen den Mock,
# ohne Test-Target (project.xcproj bleibt unverändert).
set -euo pipefail

FRONTEND="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$FRONTEND/HydroApp/HydroApp"
OUT="$(mktemp -d)/settings-tests"

source "$FRONTEND/Tests/Support/swift-flags.sh"
swiftc "${SWIFT_FLAGS[@]}" -o "$OUT" \
  "$SRC"/Models/*.swift "$SRC"/Client/*.swift "$SRC/App/AppState.swift" \
  "$SRC/Views/Control/ControlRules.swift" "$SRC/Views/Control/ControlModel.swift" \
  "$SRC/Views/Care/CareRules.swift" "$SRC/Views/Care/AutoDosingRules.swift" "$SRC/Views/Home/HomeRules.swift" "$SRC/Views/Climate/ClimateRules.swift" "$SRC/Views/Home/PhRules.swift" "$SRC/Views/Home/ValueRules.swift" "$SRC/Views/Dashboard/TileAssessment.swift" \
  "$SRC/App/AppMode.swift" "$SRC"/Views/Settings/SettingsMenu.swift "$SRC"/Views/Settings/HerbRules.swift "$SRC"/Views/Settings/HerbStore.swift "$SRC"/Views/Settings/SettingsRules.swift "$SRC"/Views/Settings/ThresholdRules.swift "$SRC"/Views/Settings/SettingsModel.swift "$SRC"/Views/Settings/CalibrationModel.swift \
  "$FRONTEND/Tests/Support/ScriptedDeviceClient.swift" "$FRONTEND/Tests/SettingsTests/main.swift" 2>&1 | grep -E "error|warning" | head -40 || true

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

# Kein Zahlenfeld mit SwiftUI-Format: Es las „2.4“ im Deutschen still als 2,0.
if grep -rnE 'TextField\(.*(value:|format:)' "$SRC" --include=*.swift; then
  echo "FEHLER Eingabe: TextField mit Zahlenformat"; exit 1
fi
echo "ok   Eingabe: kein TextField mit Zahlenformat"

# Entwicklermodus ab Werk aus (Schritt H12b): Jede @AppStorage-Vorgabe für den Modus ist `.standard`, und
# nur der Schalter in den Einstellungen setzt `appMode` (kein Mock-/Debug-/Reset-Code stellt ihn ungefragt um).
fails=0
while IFS= read -r line; do
  case "$line" in *"= .standard"*) ;; *) echo "FEHLER Modus: Vorgabe nicht .standard: $line"; fails=$((fails+1));; esac
done < <(grep -rhE '@AppStorage\(AppMode\.storageKey\)' "$SRC" --include=*.swift)
setters=$(grep -rlE '\bappMode\s*=[^=]' "$SRC" --include=*.swift | sed "s|$SRC/||" | sort | tr '\n' ' ')
if [ "$setters" != "Views/Settings/Pages/DisplayPage.swift " ]; then
  echo "FEHLER Modus: appMode wird gesetzt in: $setters"; fails=$((fails+1))
fi
if grep -rqE 'UserDefaults.*(appMode|AppMode)|"appMode"' "$SRC" --include=*.swift --exclude=AppMode.swift; then
  echo "FEHLER Modus: appMode wird an anderer Stelle direkt in UserDefaults geschrieben"; fails=$((fails+1))
fi
[ "$fails" -eq 0 ] && echo "ok   Modus: Entwicklermodus ab Werk aus, nur der Schalter setzt ihn"
[ "$fails" -eq 0 ] || exit 1

# Datenschutz-Manifest (Schritt R3): Datei gültig, kein Tracking, keine gesammelten Daten, UserDefaults mit Grund CA92.1
# (nur app-eigene Daten). Required-Reason-APIs ohne Eintrag (Dateizeitstempel, Systemstartzeit, Speicherplatz,
# aktive Tastaturen) dürfen im Quelltext nicht vorkommen; kommen sie doch vor, muss das Manifest sie nennen.
PRIV="$SRC/PrivacyInfo.xcprivacy"
fails=0
plutil -lint "$PRIV" >/dev/null || { echo "FEHLER Datenschutz: Manifest ungültig"; fails=$((fails+1)); }
[ "$(plutil -extract NSPrivacyTracking raw "$PRIV")" = "false" ] || { echo "FEHLER Datenschutz: NSPrivacyTracking nicht false"; fails=$((fails+1)); }
[ "$(plutil -extract NSPrivacyTrackingDomains raw "$PRIV")" = "0" ] || { echo "FEHLER Datenschutz: Tracking-Domains nicht leer"; fails=$((fails+1)); }
[ "$(plutil -extract NSPrivacyCollectedDataTypes raw "$PRIV")" = "0" ] || { echo "FEHLER Datenschutz: gesammelte Daten nicht leer"; fails=$((fails+1)); }
declared=$(plutil -extract NSPrivacyAccessedAPITypes xml1 -o - "$PRIV")
echo "$declared" | grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' || { echo "FEHLER Datenschutz: UserDefaults nicht deklariert"; fails=$((fails+1)); }
echo "$declared" | grep -q 'CA92.1' || { echo "FEHLER Datenschutz: Grund CA92.1 fehlt"; fails=$((fails+1)); }
check_api() { # Muster, Kategorie
  if grep -rqE "$1" "$SRC" --include=*.swift && ! echo "$declared" | grep -q "$2"; then
    echo "FEHLER Datenschutz: $2 benutzt, aber nicht im Manifest ($1)"; fails=$((fails+1))
  fi
}
check_api 'creationDate|modificationDate|contentModificationDate|fileModificationDate|attributesOfItem|\bstat\(|getattrlist' NSPrivacyAccessedAPICategoryFileTimestamp
check_api 'systemUptime|mach_absolute_time' NSPrivacyAccessedAPICategorySystemBootTime
check_api 'volumeAvailableCapacity|volumeTotalCapacity|systemFreeSize|systemSize|statfs|statvfs' NSPrivacyAccessedAPICategoryDiskSpace
check_api 'activeInputModes' NSPrivacyAccessedAPICategoryActiveKeyboards
[ "$fails" -eq 0 ] && echo "ok   Datenschutz: Manifest gültig, kein Tracking, keine undeklarierten Required-Reason-APIs"
[ "$fails" -eq 0 ] || exit 1
