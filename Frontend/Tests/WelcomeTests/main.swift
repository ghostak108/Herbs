import Foundation

// Test des Willkommensbildschirms (WelcomeRules). Aufruf: run-welcome-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

check(WelcomeRules.pages.count == 4, "4 Funktionsseiten")
check(WelcomeRules.pageCount == 5, "5 Seiten mit Titelseite")
check(WelcomeRules.seenKey == "welcomeSeen", "Merker-Schlüssel")
check(WelcomeRules.termsLine == nil, "AGB-Zeile nur mit Noahs Text (noch leer)")
check(WelcomeRules.tagline.hasPrefix("Konfiguriere"), "Zeile der Vorlage")

let forbidden = ["push", "klima", "licht", "hydroponik", "zentrale", "assistent", "benachrichtig"]
for (i, p) in WelcomeRules.pages.enumerated() {
    check(!p.title.isEmpty && !p.symbol.isEmpty && p.text.count > 20, "Seite \(i + 1) vollständig")
    check(p.text.count <= 140, "Seite \(i + 1) kurz: \(p.text.count) Zeichen")
    let all = (p.title + " " + p.text).lowercased()
    for w in forbidden { check(!all.contains(w), "Seite \(i + 1) nennt nichts Fehlendes: \(w)") }
}
check(Set(WelcomeRules.pages.map(\.title)).count == 4, "Titel verschieden")
check(WelcomeRules.pages[2].text.contains("in der App"), "Meldungen nur in der App")

check(WelcomeRules.page(at: 0) == nil && WelcomeRules.page(at: 5) == nil, "Titelseite/außerhalb ohne Eintrag")
check(WelcomeRules.page(at: 1)?.title == "Alles im Blick" && WelcomeRules.page(at: 4)?.title == "Los geht’s", "Seitenindex")
check(!WelcomeRules.isLast(3) && WelcomeRules.isLast(4) && WelcomeRules.isLast(9), "letzte Seite")
check(WelcomeRules.clamped(-2) == 0 && WelcomeRules.clamped(2) == 2 && WelcomeRules.clamped(9) == 4, "Index begrenzt")

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
