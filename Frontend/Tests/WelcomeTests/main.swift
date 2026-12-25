import CoreGraphics
import Foundation

// Test des Willkommensbildschirms (WelcomeRules). Aufruf: run-welcome-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

check(WelcomeRules.seenKey == "welcomeSeen", "Merker-Schlüssel")
check(WelcomeRules.termsLine == nil, "AGB-Zeile nur mit Noahs Text (noch leer)")
check(WelcomeRules.tagline == "Dein Kräutergarten für die Küche", "freigegebene Zeile (C62, W-2)")
// A7: Untertitel in normaler Schreibung (nicht in Versalien gespeichert), kurz genug für zwei Zeilen.
check(WelcomeRules.tagline != WelcomeRules.tagline.uppercased(), "Untertitel nicht in Versalien")
check(WelcomeRules.tagline.count <= 60, "Untertitel kurz")
// Keine Versprechen, die es nicht gibt.
let forbidden = ["push", "hydroponik", "zentrale", "benachrichtig", "bluetooth", "hotspot"]
for w in forbidden { check(!WelcomeRules.tagline.lowercased().contains(w), "Untertitel nennt nichts Fehlendes: \(w)") }
// Einrichtung und Willkommen teilen sich keinen Merker.
check(WelcomeRules.seenKey != SetupRules.doneKey, "getrennte Merker")

// C64: Der Kreis vom Finger aus muss jede Ecke erreichen, egal wo getippt wird.
let screen = CGSize(width: 300, height: 400)
check(WelcomeRules.revealRadius(from: .zero, in: screen) == 500, "Kreis aus der Ecke: Diagonale")
check(WelcomeRules.revealRadius(from: CGPoint(x: 150, y: 200), in: screen) == 250, "Kreis aus der Mitte: halbe Diagonale")
for tap in [CGPoint(x: 40, y: 380), CGPoint(x: 260, y: 350), CGPoint(x: 150, y: 10)] {
    let radius = WelcomeRules.revealRadius(from: tap, in: screen)
    let corners = [CGPoint.zero, CGPoint(x: 300, y: 0), CGPoint(x: 0, y: 400), CGPoint(x: 300, y: 400)]
    check(corners.allSatisfy { hypot($0.x - tap.x, $0.y - tap.y) <= radius + 0.001 }, "Kreis deckt alle Ecken ab \(tap)")
}

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
