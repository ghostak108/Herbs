import Foundation

// Test der Hilfe (HelpRules): jeder Alarmcode und Sperrgrund hat einen Text, Meldungen führen zur richtigen Seite.
// Aufruf: run-help-tests.sh

var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

func complete(_ t: HelpTopic) -> Bool {
    !t.title.isEmpty && !t.meaning.isEmpty && [true, false].allSatisfy { dev in
        let steps = t.steps(developer: dev)
        return !steps.isEmpty && steps.allSatisfy { !$0.isEmpty && !$0.hasSuffix(": ") }
    }
}
func ev(_ type: String, _ data: [String: JSONValue] = [:]) -> DeviceEvent {
    DeviceEvent(tUtc: Date(timeIntervalSince1970: 1_800_000_000), type: type, data: data)
}

// MARK: Vollständigkeit
for t in HelpTopic.allCases { check(complete(t), "\(t.rawValue): Titel, Erklärung und Schritte") }
check(Set(HelpTopic.allCases.map(\.title)).count == HelpTopic.allCases.count, "Titel eindeutig")

// Alarmcodes aus API.md Abschnitt 4: je Messgröße _low, _high und Sensorfehler, dazu die allgemeinen.
let fixed = ["level_empty", "dosing_limit_reached", "sd_error", "time_not_set", "failsafe_active"]
let metricCodes = Metric.allCases.flatMap { ["\($0.rawValue)_low", "\($0.rawValue)_high", "sensor_error:\($0.rawValue)"] }
for code in fixed + metricCodes {
    check(HelpTopic.forAlarm(code) != .unknownWarning, "Alarm \(code): eigene Hilfe")
    check(complete(HelpTopic.forAlarm(code)), "Alarm \(code): Text vollständig")
}
check(HelpTopic.forAlarm("etwas_neues") == .unknownWarning, "unbekannter Code: allgemeine Hilfe")
check(HelpTopic.forAlarm("sensor_error:neu") == .sensorError, "unbekannter Sensorfehler")
check(HelpTopic.forAlarm("sensor_error:level_pct") == .levelSensor, "Füllstandsensor hat eigene Seite")

// Sperrgründe der automatischen Düngung und abgelehnte Befehle (409).
for r in AutoDosingBlockReason.allCases {
    check(complete(HelpTopic.forBlock(r)), "Sperrgrund \(r.rawValue): Text vollständig")
    check((HelpTopic.forBlock(r) == .unknownPause) == (r == .unknown), "Sperrgrund \(r.rawValue): eigene Hilfe")
}
for code in ["dosing_busy", "dosing_too_soon", "dosing_limit_reached", "not_calibrated", "circulation_off", "dry_run_protection"] {
    check(HelpTopic.forCommand(code) != nil, "Befehl abgelehnt (\(code)): Hilfe")
}
check(HelpTopic.forCommand("bad_request") == nil, "kein Sperrgrund: keine Hilfe")

// MARK: Bereiche
check(HelpArea.allCases.flatMap(\.topics).count == HelpTopic.allCases.count, "jedes Thema in genau einem Bereich")
for a in HelpArea.allCases { check(!a.topics.isEmpty && !a.title.isEmpty && !a.detail.isEmpty && !a.symbol.isEmpty, "Bereich \(a.rawValue) vollständig") }
check(HelpArea.water.topics.first == .tankEmpty && HelpArea.device.topics.first == .offline, "Wichtigstes steht oben")

// MARK: Wege je Modus: nur Tabs nennen, die es dort gibt
for t in HelpTopic.allCases {
    for s in t.steps(developer: true) { check(!s.contains("„Meldungen“") && !s.contains("„Pflege“") && !s.contains("Entwicklermodus"), "\(t.rawValue): Weg im Entwicklermodus") }
    for s in t.steps(developer: false) where !s.contains("Entwicklermodus") { check(!s.contains("„Ereignisse“") && !s.contains("„Steuerung“"), "\(t.rawValue): Weg im Standardmodus") }
}

// MARK: Suche
check(HelpHits.search("", developer: false) == nil && HelpHits.search("  \n", developer: false) == nil, "leer: Bereiche zeigen")
let pump = HelpHits.search("pumpe", developer: false)!
check(pump.topics.contains(.pumpOff) && pump.topics.contains(.tankEmpty) && pump.topics.contains(.notCalibrated), "Pumpe: Titel und Text")
let titled = pump.topics.map { $0.title.lowercased().contains("pumpe") }
check(titled == titled.filter { $0 } + titled.filter { !$0 }, "Treffer im Titel zuerst")
check(Set(pump.topics).count == pump.topics.count, "keine Doppelten")
check(HelpHits.search("SAURE", developer: false)!.topics.contains(.acidity), "ohne Umlaut und Großschreibung")
check(HelpHits.search("wasser kalt", developer: false)!.topics.first == .waterTemp, "mehrere Wörter, alle müssen vorkommen")
check(HelpHits.search("qwertz", developer: false)!.isEmpty, "kein Treffer")
check(HelpHits.search("ppm", developer: false)!.isEmpty && !HelpHits.search("ppm", developer: true)!.isEmpty, "Einheiten nur im Entwicklermodus")

// MARK: Link aus Meldungen
check(HelpTopic.forEvent(ev("alarm_raised", ["code": .string("level_empty")])) == .tankEmpty, "Alarm Tank leer")
check(HelpTopic.forEvent(ev("alarm_raised", ["code": .string("ph_high")])) == .acidity, "Alarm pH")
check(HelpTopic.forEvent(ev("auto_dosing_blocked", ["reason": .string("wifi_lost")])) == .wifiLost, "Sperre WLAN")
check(HelpTopic.forEvent(ev("auto_dosing_blocked", ["reason": .string("neu")])) == .unknownPause, "unbekannte Sperre")
check(HelpTopic.forEvent(ev("failsafe_entered")) == .failsafe, "Notprogramm")
check(HelpTopic.forEvent(ev("dosing_finished", ["aborted": .bool(true), "reason": .string("tank_empty")])) == .tankEmpty, "Abbruch Tank")
check(HelpTopic.forEvent(ev("auto_dose_finished", ["aborted": .bool(true)])) == .doseAborted, "Abbruch ohne Grund")
check(HelpTopic.forEvent(ev("dosing_finished", ["aborted": .bool(true), "reason": .string("user")])) == nil, "selbst gestoppt: kein Link")
for type in ["alarm_cleared", "dosing_started", "dosing_finished", "circulation_changed", "settings_changed", "failsafe_left", "neu"] {
    check(HelpTopic.forEvent(ev(type)) == nil, "\(type): kein Link")
}

// Jede als wichtig oder Hinweis eingestufte Warnmeldung hat einen Link.
for code in fixed + metricCodes + ["etwas_neues"] {
    let e = ev("alarm_raised", ["code": .string(code), "severity": .string("warning")])
    if MessagesRules.severity(of: e) != .info { check(HelpTopic.forEvent(e) != nil, "Meldung \(code): Link") }
}

// MARK: Glossar
for dev in [true, false] {
    let entries = Glossary.entries(developer: dev)
    check(entries.allSatisfy { !$0.term.isEmpty && !$0.text.isEmpty }, "Glossar ohne leere Einträge")
    check(Set(entries.map(\.term)).count == entries.count, "Begriffe eindeutig")
    for word in ["EC", "pH", "düngt"] { check(entries.contains { $0.term.contains(word) }, "Glossar erklärt \(word)") }
    check(entries.contains { $0.term == "TDS" } == dev, "TDS nur im Entwicklermodus")
    check(entries.contains { ($0.term + $0.text).contains("mS/cm") } == dev, "Einheit nur im Entwicklermodus")
}

print("\(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
