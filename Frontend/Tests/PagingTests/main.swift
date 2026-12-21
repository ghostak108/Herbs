import CoreGraphics

// Test der Einrast-Zielberechnung (PagingRules). Aufruf: run-paging-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let P: CGFloat = 874
func t(_ start: CGFloat, _ proposed: CGFloat, _ v: CGFloat) -> CGFloat? { PagingRules.target(start: start, proposed: proposed, velocity: v, pageHeight: P) }

// Aus der Bühne
check(t(0, 300, 0.0) == P, "langsam, 34 % hoch -> Werte")
check(t(0, 100, 0.0) == 0, "langsam, 11 % hoch -> zurück zur Bühne")
check(t(0, 157, 0.0) == 0, "langsam, 157 (knapp unter 18 % = 157,3) -> Bühne")
check(t(0, 158, 0.0) == P, "langsam, 158 (knapp über 18 %) -> Werte")
check(t(0, 20, 0.5) == P, "kurzer schneller Flick hoch -> Werte")
check(t(0, 600, -0.5) == 0, "Flick runter aus der Bühne -> Bühne (Gummiband)")
check(t(0, -40, -0.5) == 0, "Überziehen oben -> Bühne")
// Aus den Werten (Befund D: kurzer Flick runter darf nicht zur Bühne springen)
check(t(P, 862, -0.5) == P, "kurzer Flick runter (Ziel 862) -> bleibt auf der Kante")
check(t(P, 800, -0.5) == P, "Flick runter (Ziel 800) -> Kante")
check(t(P, 716, -0.5) == 0, "Ziel 716 (knapp unter 82 % = 716,7) -> Bühne")
check(t(P, 717, -0.5) == P, "Ziel 717 (knapp über 82 %) -> Kante")
check(t(P, 600, -0.5) == 0, "klarer Wisch runter -> Bühne")
check(t(P, 800, 0.0) == P, "langsam 74 pt runter -> Kante")
check(t(P, 300, 0.0) == 0, "langsam weit runter -> Bühne")
check(t(P, 1000, 0.5) == nil, "Wisch hoch in den Werten -> frei")
check(t(P, 874, 0.5) == nil, "Ziel genau auf der Kante, unten bleibend -> frei")
check(t(1500, 1200, -0.5) == nil, "tief in den Werten, Ziel noch darunter -> frei")
check(t(1500, 600, -0.8) == 0, "tief in den Werten, weiter Flick -> Bühne")
check(t(1500, 850, -0.5) == P, "tief in den Werten, Ziel knapp über der Kante -> Kante, nicht Bühne")
check(t(870, 800, -0.5) == P, "Überschwingen 870 zählt als Werte-Seite (Toleranz)")
// Mitten zwischen den Seiten: Ziel kommt wie bei der Bühne (untere Hälfte 18 %, obere 82 %); der Ruhefall wird von restCorrection abgefangen
check(t(300, 600, 0.5) == P, "Start 300, Wisch hoch -> Werte")
check(t(600, 300, -0.5) == 0, "Start 600, Wisch runter -> Bühne")
// Ruhe-Korrektur
func r(_ o: CGFloat) -> CGFloat? { PagingRules.restCorrection(offset: o, pageHeight: P) }
check(r(0) == nil, "Ruhe auf Bühne -> nichts")
check(r(-5) == nil, "Gummiband oben -> nichts")
check(r(P) == nil, "Ruhe auf Kante -> nichts")
check(r(1000) == nil, "Ruhe in den Werten -> nichts")
check(r(P - 3) == nil, "Toleranz an der Kante -> nichts")
check(r(172.7) == 0, "Ruhe bei 172,7 (Befund E) -> Bühne")
check(r(436) == 0, "knapp unter der Mitte (437) -> Bühne")
check(r(438) == P, "knapp über der Mitte -> Werte")
check(r(800) == P, "Ruhe bei 800 -> Werte")
check(r(5) == 0, "Ruhe bei 5 -> Bühne")
check(PagingRules.target(start: 0, proposed: 300, velocity: 0, pageHeight: 0) == nil, "Seitenhöhe 0 -> nil")

// Ruhe-Invariante (Q2c-1): Für JEDES Ziel und JEDE Ruhelage gilt: Ruhelage ∈ {0} ∪ [page - Toleranz, max], nie dazwischen.
// Ziel nach dem Loslassen = `target ?? proposed`; danach greift das Sicherheitsnetz (`restCorrection`).
for page: CGFloat in [1, 50, 100, 874, 1300, 3000] {
    let tol = PagingRules.tolerance
    var bad = 0
    for start in stride(from: -200 as CGFloat, through: page + 600, by: 7) {
        for proposed in stride(from: -200 as CGFloat, through: page + 900, by: 11) {
            for v: CGFloat in [-3, -0.5, -0.04, 0, 0.04, 0.5, 3] {
                let landing = PagingRules.target(start: start, proposed: proposed, velocity: v, pageHeight: page) ?? proposed
                // Ohne Netz: Ziel selbst nie zwischen den Seiten (außer Gummiband oben, das UIKit auf 0 zurückfedert)
                if landing > tol / 2 && landing < page - tol { bad += 1 }
                let settled = PagingRules.restCorrection(offset: landing, pageHeight: page) ?? landing
                if settled > tol / 2 && settled < page - tol { bad += 1 }
            }
        }
    }
    check(bad == 0, "Ruhe-Invariante bei Seitenhöhe \(Int(page)): \(bad) Verstöße")
}
for off in stride(from: -50 as CGFloat, through: 4000, by: 1) {
    let settled = PagingRules.restCorrection(offset: off, pageHeight: 874) ?? off
    check(!(settled > 4 && settled < 866), "Sicherheitsnetz lässt \(off) zwischen den Seiten")
}

// Knopf-Ziele (N2d): immer exakte Ruhelagen, vom Sicherheitsnetz unangetastet und von `target` bei Stillstand nicht verschoben.
for page: CGFloat in [1, 50, 874, 1300, 3000] {
    let vals = PagingRules.restOffset(toValues: true, pageHeight: page), stage = PagingRules.restOffset(toValues: false, pageHeight: page)
    check(vals == page && stage == 0, "restOffset Seitenhöhe \(Int(page))")
    check(PagingRules.restCorrection(offset: vals, pageHeight: page) == nil, "Werte-Ruhelage bleibt bei Seitenhöhe \(Int(page))")
    check(PagingRules.restCorrection(offset: stage, pageHeight: page) == nil, "Bühnen-Ruhelage bleibt bei Seitenhöhe \(Int(page))")
    check(PagingRules.target(start: vals, proposed: vals, velocity: 0, pageHeight: page) == nil, "Stillstand auf Werten bleibt (Seitenhöhe \(Int(page)))")
    check(PagingRules.target(start: stage, proposed: stage, velocity: 0, pageHeight: page) == 0, "Stillstand auf Bühne bleibt (Seitenhöhe \(Int(page)))")
}
check(PagingRules.restOffset(toValues: true, pageHeight: -5) == 0, "restOffset ohne gültige Seitenhöhe")

print(failures == 0 ? "Paging-Tests ok (\(checks) Prüfungen)" : "Paging-Tests: \(failures) Fehler von \(checks)")
exit(failures == 0 ? 0 : 1)
