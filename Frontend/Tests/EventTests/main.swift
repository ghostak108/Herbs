import Foundation

// Test der Ereignisdarstellung (EventRules). Aufruf: run-event-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let t = Date(timeIntervalSince1970: 1_800_000_000)
func ev(_ type: String, _ data: [String: JSONValue] = [:], at: Date = t) -> DeviceEvent { DeviceEvent(tUtc: at, type: type, data: data) }
func p(_ e: DeviceEvent) -> EventPresentation { EventRules.presentation(for: e) }

let raised = p(ev("alarm_raised", ["code": .string("water_temp_C_high"), "severity": .string("warning"), "value": .number(26.4), "limit": .number(26)]))
check(raised.title.contains("Wassertemperatur zu hoch"), "Alarmtitel: \(raised.title)")
check(raised.tone == .warning, "Warnung")
check(raised.detail?.contains("Grenze") == true, "Wert und Grenze")
check(p(ev("alarm_raised", ["code": .string("sd_error"), "severity": .string("critical")])).tone == .critical, "kritisch")
check(p(ev("alarm_raised")).title.hasPrefix("Alarm:"), "alarm_raised ohne Daten stürzt nicht")
check(p(ev("alarm_cleared", ["code": .string("level_empty")])).title.contains("Tank leer"), "alarm_cleared")
check(p(ev("dosing_started", ["volume_ml": .number(2.5), "source": .string("app")])).detail?.contains("von der App") == true, "dosing_started Quelle")
let fin = p(ev("dosing_finished", ["dosed_ml": .number(2), "source": .string("schedule"), "aborted": .bool(false)]))
check(fin.title == "Dosierung beendet" && fin.detail?.contains("nach Zeitplan") == true, "dosing_finished")
let ab = p(ev("dosing_finished", ["dosed_ml": .number(0), "aborted": .bool(true)]))
check(ab.title == "Dosierung abgebrochen" && ab.tone == .warning, "abgebrochen")
check(p(ev("circulation_changed", ["on": .bool(true), "mode": .string("on"), "reason": .string("manual")])).title == "Tauchpumpe eingeschaltet", "Pumpe an")
check(p(ev("circulation_changed", ["on": .bool(false), "mode": .string("auto")])).detail == "Modus: Zeitplan", "Pumpe aus, auto")
check(p(ev("settings_changed", ["settings_rev": .number(8)])).detail == nil, "settings_changed (E4: ohne Revisionsnummer)")
check(p(ev("failsafe_entered")).tone == .critical && p(ev("failsafe_left")).tone == .good, "Failsafe")
check(p(ev("etwas_neues")).title == "Ereignis: etwas_neues", "unbekannter Typ")

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 10))!
let day1b = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 23))!
let day2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9))!
let groups = EventRules.groupedByDay([ev("a", at: day2), ev("b", at: day1), ev("c", at: day1b)], calendar: cal)
check(groups.count == 2, "zwei Tage")
check(groups.first?.events.map(\.type) == ["c", "b"], "neueste zuerst: \(groups.first?.events.map(\.type) ?? [])")
check(EventRules.groupedByDay([], calendar: cal).isEmpty, "leer")

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
