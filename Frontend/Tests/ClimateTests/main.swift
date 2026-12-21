import Foundation

// Test von ClimateRules. Aufruf: run-climate-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

// Älteres Gerät ohne `climate`: aus, kein Sensor.
check(ClimateRules.resolved(nil) == ClimateRules.missing, "fehlendes climate = off/sensor_missing")
check(ClimateRules.title(nil) == "Klima aus" && ClimateRules.reasonText(nil) == "Kein Klimasensor gefunden.", "Text ohne climate")
check(ClimateRules.effectText(nil) == nil, "kein Effekt ohne climate")

// Alle Zustände und Gründe haben Klartext, ohne Rohschlüssel.
for phase in [ClimatePhase.off, .idle, .adjusting, .blocked, .unknown] {
    let t = ClimateRules.title(ClimateState(state: phase, reason: nil, effect: nil))
    check(!t.isEmpty && !t.contains("_"), "Titel \(phase)")
}
let reasons: [ClimateReason] = [.sensorMissing, .disabled, .tooWarm, .tooCold, .tooHumid, .tooDry, .dryRunProtection, .failsafe, .unknown]
for r in reasons {
    let t = ClimateRules.reasonText(ClimateState(state: .blocked, reason: r, effect: nil)) ?? ""
    check(!t.isEmpty && !t.contains("_") && t.hasSuffix("."), "Grund \(r)")
}
check(ClimateRules.reasonText(ClimateState(state: .idle, reason: nil, effect: nil)) == nil, "kein Grund = kein Satz")

// Effekt: `none` zeigt nichts, unbekannt ist generisch.
check(ClimateRules.effectText(ClimateState(state: .idle, reason: nil, effect: ClimateEffect.none)) == nil, "effect none")
check(ClimateRules.effectText(ClimateState(state: .adjusting, reason: .tooWarm, effect: .pumpCycleShortened)) == "Die Pumpe läuft kürzer.", "kürzer")
check(ClimateRules.effectText(ClimateState(state: .adjusting, reason: .tooDry, effect: .pumpCycleExtended)) == "Die Pumpe läuft länger.", "länger")
check(ClimateRules.effectText(ClimateState(state: .adjusting, reason: nil, effect: .unknown)) == "Die Anlage passt sich an.", "unbekannter Effekt generisch")

// Unbekannte Schlüssel aus dem JSON (neuere Firmware) werden zu .unknown, nicht zum Absturz.
let json = #"{"state":"cooling","reason":"hail","effect":"fan_on"}"#.data(using: .utf8)!
let decoded = try? JSONDecoder().decode(ClimateState.self, from: json)
check(decoded == ClimateState(state: .unknown, reason: .unknown, effect: .unknown), "unbekannte Schlüssel → unknown")

// Anzeige nur bei vorhandenem Sensor.
check(!ClimateRules.isShown(nil) && !ClimateRules.isShown(.notInstalled), "ohne Sensor ausblenden")
check(ClimateRules.isShown(.ok) && ClimateRules.isShown(.stale) && ClimateRules.isShown(.error) && ClimateRules.isShown(.missing), "mit Sensor (auch ausgefallen) anzeigen")

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
