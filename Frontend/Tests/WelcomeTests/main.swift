import Foundation

// Test des Willkommensbildschirms (WelcomeRules). Aufruf: run-welcome-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

check(WelcomeRules.seenKey == "welcomeSeen", "Merker-Schlüssel")
check(WelcomeRules.termsLine == nil, "AGB-Zeile nur mit Noahs Text (noch leer)")
check(WelcomeRules.tagline.hasPrefix("Konfiguriere"), "Zeile der Vorlage")
// A7: Untertitel in normaler Schreibung (nicht in Versalien gespeichert), kurz genug für zwei Zeilen.
check(WelcomeRules.tagline != WelcomeRules.tagline.uppercased(), "Untertitel nicht in Versalien")
check(WelcomeRules.tagline.count <= 60, "Untertitel kurz")
// Keine Versprechen, die es nicht gibt.
let forbidden = ["push", "hydroponik", "zentrale", "benachrichtig", "bluetooth", "hotspot"]
for w in forbidden { check(!WelcomeRules.tagline.lowercased().contains(w), "Untertitel nennt nichts Fehlendes: \(w)") }
// Einrichtung und Willkommen teilen sich keinen Merker.
check(WelcomeRules.seenKey != SetupRules.doneKey, "getrennte Merker")

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
