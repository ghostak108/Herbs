import Foundation

// Test der Meldungs-Logik (MessagesRules). Aufruf: run-messages-tests.sh

var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func ev(_ type: String, _ data: [String: JSONValue] = [:], at s: TimeInterval = 0) -> DeviceEvent {
    DeviceEvent(tUtc: t0.addingTimeInterval(s), type: type, data: data)
}
func raised(_ code: String, critical: Bool = false, at s: TimeInterval = 0) -> DeviceEvent {
    ev("alarm_raised", ["code": .string(code), "severity": .string(critical ? "critical" : "warning")], at: s)
}
func cleared(_ code: String, at s: TimeInterval = 0) -> DeviceEvent { ev("alarm_cleared", ["code": .string(code)], at: s) }

// MARK: Schweregrad
check(MessagesRules.severity(of: raised("level_empty", critical: true)) == .important, "Tank leer: Wichtig")
check(MessagesRules.severity(of: raised("ec_mS_cm_low")) == .hint, "Nährstoffe zu wenig (Warnung): Hinweis")
check(MessagesRules.severity(of: raised("ph_high", critical: true)) == .important, "pH kritisch: Wichtig")
check(MessagesRules.severity(of: cleared("ph_high")) == .info, "Alarm vorbei: Info")
check(MessagesRules.severity(of: ev("failsafe_entered")) == .important, "Sicherheitspause: Wichtig")
check(MessagesRules.severity(of: ev("failsafe_left")) == .info, "Sicherheitspause vorbei: Info")
check(MessagesRules.severity(of: ev("dosing_finished", ["aborted": .bool(true)])) == .hint, "Düngen abgebrochen: Hinweis")
check(MessagesRules.severity(of: ev("dosing_finished")) == .info, "Düngen fertig: Info")
check(MessagesRules.severity(of: ev("circulation_changed", ["on": .bool(true)])) == .info, "Pumpe: Info")
check(MessagesRules.severity(of: ev("settings_changed")) == .info, "Einstellungen: Info")
check(MessagesRules.severity(of: ev("etwas_neues")) == .info, "Unbekannter Typ: Info")
check(MessageSeverity.info < .hint && MessageSeverity.hint < .important, "Reihenfolge der Stufen")
check(MessageSeverity.allCases.map(\.word) == ["Info", "Hinweis", "Wichtig"], "Wörter der Stufen")
for code in ["air_temp_C_high", "sensor_error:ph", "sd_error", "time_not_set", "unbekannt_xyz"] {
    for crit in [false, true] { _ = MessagesRules.severity(of: raised(code, critical: crit)) } // darf nicht abstürzen
}

// MARK: Ziel
check(MessagesRules.destination(of: raised("level_empty", critical: true)) == .care, "Tank → Pflege")
check(MessagesRules.destination(of: raised("level_pct_low")) == .care, "Wasserstand niedrig → Pflege")
check(MessagesRules.destination(of: raised("ec_mS_cm_low")) == .history, "Nährstoffe → Verlauf")
check(MessagesRules.destination(of: raised("water_temp_C_high")) == .history, "Wassertemperatur → Verlauf")
check(MessagesRules.destination(of: cleared("ph_low")) == .home && MessagesRules.destination(of: raised("ph_high")) == .home, "pH → Start (kein einfacher Verlauf)")
check(MessagesRules.destination(of: raised("sensor_error:ph")) == .home, "Sensorfehler → Start")
check(["lux_low", "air_temp_C_high", "air_humidity_pct_low"].allSatisfy { MessagesRules.destination(of: raised($0)) == .history }, "Licht und Luft → Verlauf")
check(MessagesRules.destination(of: raised("sensor_error:lux")) == .home, "Sensorfehler Licht → Start")
// C63: Kopfkarte sagt dasselbe wie Start und führt weiter
func summary(_ level: HomeLevel, _ action: HomeAction? = nil) -> HomeSummary { HomeSummary(level: level, headline: "Aussage", hint: "Hinweis", cards: [], items: [], action: action) }
func head(_ level: HomeLevel, _ action: HomeAction? = nil, _ data: DataStatus = .current) -> MessagesHead? { MessagesRules.head(summary: summary(level, action), data: data) }
for level in [HomeLevel.good, .settling] {
    check(head(level)?.level == .good && head(level)?.title == "Alles ruhig" && head(level)?.button == nil, "Kopf \(level): ruhig")
}
for level in [HomeLevel.notice, .action, .unknown] {
    check(head(level)?.level == level && head(level)?.title == "Aussage" && head(level)?.detail == "Hinweis" && head(level)?.button == .go(.home), "Kopf \(level): wie Start, mit Weg dorthin")
}
check(head(.action, .alarmHelp("level_empty"))?.button == .help(.alarmHelp("level_empty")), "Kopf rot: „Was tun?“ zur Ursache")
check(head(.notice, .blockHelp(.notCalibrated))?.button == .help(.blockHelp(.notCalibrated)), "Kopf Einrichtung: Hilfe")
check(head(.notice, .resumePump)?.button == .go(.care) && head(.notice, .choosePlan)?.button == .go(.care), "Kopf pausiert, ohne Zeitplan → Pflege")
for data in DataStatus.allCases where data != .current {
    check(head(.good, nil, data)?.level == .unknown && head(.action, .alarmHelp("x"), data)?.button == nil, "Kopf \(data): nie grün, kein Knopf")
    check(MessagesRules.head(summary: nil, data: data)?.level == .unknown, "Kopf \(data): sagt es auch, wenn es nie lesbare Werte gab")
}
check(MessagesRules.head(summary: nil, data: .current) == nil, "Kopf ohne Zustand: nichts behaupten")
check(MessagesRules.destination(of: raised("sd_error")) == .home, "Allgemeiner Alarm → Start")
check(MessagesRules.destination(of: ev("dosing_started")) == .care, "Düngen → Pflege")
check(MessagesRules.destination(of: ev("circulation_changed")) == .care, "Pumpe → Pflege")
check(MessagesRules.destination(of: ev("failsafe_entered")) == .care, "Sicherheitspause → Pflege")
check(MessagesRules.destination(of: ev("settings_changed")) == .settings, "Einstellungen → Einstellungen")
check(MessagesRules.destination(of: ev("etwas_neues")) == nil, "Unbekannt → kein Ziel")

// MARK: Gelesen
let a = raised("level_empty", critical: true, at: 0)      // wichtig, alt
let b = raised("ec_mS_cm_low", at: 100)                   // Hinweis
let c = ev("settings_changed", at: 200)                   // Info
let d = ev("failsafe_entered", at: 300)                   // wichtig, neu
let all = [c, a, d, b]

var st = MessageReadState.empty
check(all.allSatisfy { !MessagesRules.isRead($0, in: st) }, "Leerer Zustand: nichts gelesen")
check(MessagesRules.unreadImportantCount(all, state: st) == 2, "2 ungelesene wichtige")
check(MessagesRules.unreadCount(all, state: st) == 4, "4 ungelesene insgesamt")
st = MessagesRules.markRead(a, in: st)
check(MessagesRules.isRead(a, in: st) && !MessagesRules.isRead(d, in: st), "Einzeln gelesen")
check(MessagesRules.unreadImportantCount(all, state: st) == 1, "Zählung nach Einzel-Lesen: 1")
check(MessagesRules.markRead(a, in: st) == st, "Doppelt lesen ändert nichts")
check(MessagesRules.markRead(ev("nie_gesehen", at: -5), in: MessageReadState(readUntil: t0, readIDs: [])).readIDs.isEmpty, "Unterhalb der Grenze: keine ID nötig")
let allRead = MessagesRules.markAllRead(all, in: st)
check(all.allSatisfy { MessagesRules.isRead($0, in: allRead) }, "Alles gelesen")
check(allRead.readIDs.isEmpty && allRead.readUntil == d.tUtc, "Alles gelesen: Grenze = neueste, Liste leer")
check(MessagesRules.unreadImportantCount(all, state: allRead) == 0, "Zählung nach Alles-gelesen: 0")
let later = ev("failsafe_entered", at: 400)
check(!MessagesRules.isRead(later, in: allRead), "Neuere Meldung nach Alles-gelesen ist ungelesen")
check(MessagesRules.unreadImportantCount(all + [later], state: allRead) == 1, "Zählung mit neuer Meldung: 1")
check(MessagesRules.markAllRead([], in: st) == st, "Alles gelesen ohne Meldungen ändert nichts")
check(MessagesRules.markAllRead([a], in: allRead).readUntil == d.tUtc, "Grenze geht nie zurück")
let pr = MessagesRules.pruned(MessageReadState(readUntil: nil, readIDs: [a.id, "weg@1"]), events: all)
check(pr.readIDs == [a.id], "Aufräumen: nur noch vorhandene IDs")

// MARK: Notprogramm ist eine Meldung (C63)
func pump(_ reason: String, at s: TimeInterval) -> DeviceEvent { ev("circulation_changed", ["reason": .string(reason)], at: s) }
let begin = ev("failsafe_entered", at: 1000), end = ev("failsafe_left", at: 9000)
let noise = [raised("failsafe_active", critical: true, at: 1000), raised("time_not_set", at: 1002), pump("failsafe", at: 1001), pump("failsafe", at: 1900),
             cleared("failsafe_active", at: 9000), cleared("time_not_set", at: 9001)]
check(MessagesRules.listed([begin] + noise + [end]) == [begin, end], "Notprogramm: Beginn und Ende, sonst nichts")
check(MessagesRules.unreadImportantCount([begin] + noise, state: .empty) == 1, "Notprogramm: eine 1 am Tab")
check(MessagesRules.listed([raised("time_not_set", at: 880), begin]) == [begin], "Warnung bis 120 s vor dem Beginn gehört dazu")
check(MessagesRules.listed([raised("time_not_set", at: 800), begin]).count == 2, "Früher: eigene Meldung")
check(MessagesRules.listed(noise) == noise, "Ohne Beginn in der Liste verschwindet nichts")
check(MessagesRules.listed([begin, raised("level_empty", critical: true, at: 1000)]).count == 2, "Tank leer im Notprogramm bleibt eigene Meldung")

// MARK: Kennung (APPR-6): zwei Alarme derselben Sekunde
let same1 = raised("level_empty", critical: true, at: 500), same2 = raised("failsafe_active", critical: true, at: 500)
check(same1.id != same2.id, "Gleiche Sekunde, anderer Code: eigene Kennung")
let one = MessagesRules.markRead(same1, in: .empty)
check(MessagesRules.isRead(same1, in: one) && !MessagesRules.isRead(same2, in: one), "Einen gelesen: der andere bleibt ungelesen")
let job1 = ev("auto_dose_finished", ["job_id": .string("d-1")], at: 500), job2 = ev("auto_dose_finished", ["job_id": .string("d-2")], at: 500)
check(job1.id != job2.id, "Gleiche Sekunde, anderer Auftrag: eigene Kennung")
check(DeviceEvent(tUtc: t0, type: "x", eventId: "e-1").id != DeviceEvent(tUtc: t0, type: "x", eventId: "e-2").id, "Kennung vom Gerät zählt")

// MARK: Ereignisse vor dem ersten Zeitabgleich (1970 plus Betriebszeit)
let early = DeviceEvent(tUtc: Date(timeIntervalSince1970: 42), type: "alarm_raised",
                        data: ["code": .string("level_empty"), "severity": .string("critical")], eventId: "e-early")
let readTo = MessageReadState(readUntil: t0, readIDs: [])
check(!MessagesRules.isRead(early, in: readTo), "Ohne gültige Uhrzeit: nicht automatisch gelesen")
let earlyRead = MessagesRules.markAllRead([early, a], in: .empty)
check(MessagesRules.isRead(early, in: earlyRead) && MessagesRules.isRead(a, in: earlyRead), "Alles gelesen gilt auch ohne Uhrzeit")
check(earlyRead.readUntil == a.tUtc, "Grenze kommt nur aus gültigen Uhrzeiten")
check(MessagesRules.markAllRead([early], in: .empty).readUntil == nil, "Nur Ereignisse ohne Uhrzeit: keine Grenze 1970")

check(MessageRules.dayTitle(.distantPast) == "Uhrzeit unbekannt" && EventRules.timeText(early.tUtc) == "Uhrzeit unbekannt", "Nie „1970“ in der Anzeige")
check(MessageRules.dayInSentence(t0, now: t0) == "heute" && MessageRules.dayInSentence(t0, now: t0.addingTimeInterval(5 * 86_400)) == MessageRules.dayTitle(t0, now: t0.addingTimeInterval(5 * 86_400)), "Tag im Satz: heute klein, Datum unverändert")
// C08: Schaltungen nach Plan ausblenden, alles andere an der Pumpe bleibt.
let planned = ev("circulation_changed", ["reason": .string("schedule")])
let notable = ["manual", "failsafe", "dry_run_protection", "neu"].map { ev("circulation_changed", ["reason": .string($0)]) }
check(MessagesRules.listed([planned] + notable) == notable, "Nur Schaltungen nach Zeitplan fehlen")
let pumpPause = ev("auto_dosing_blocked", ["reason": .string("pump_off")]), tankPause = ev("auto_dosing_blocked", ["reason": .string("tank_empty")])
check(MessagesRules.listed([pumpPause, tankPause]) == [tankPause],
      "Pumpenpause nicht auflisten, andere Sperren schon")

// MARK: Automatische Dosen in Klartext (APPR-8)
let doseStart = MessageRules.presentation(for: ev("auto_dose_started", ["job_id": .string("d-1"), "volume_ml": .number(1)]))
check(doseStart.title == "Dünger wird gegeben" && doseStart.detail?.contains("Automatisch") == true, "Auto-Dosis gestartet: \(doseStart)")
let doseEnd = MessageRules.presentation(for: ev("auto_dose_finished", ["dosed_ml": .number(1), "aborted": .bool(false)]))
check(doseEnd.title == "Dünger gegeben" && doseEnd.level == .good, "Auto-Dosis fertig: \(doseEnd)")
let reasons = ["user", "tank_empty", "sensor_error", "circulation_off", "time_not_set", "wifi_lost", "rate_limit", "daily_limit",
               "not_calibrated", "busy", "volume_out_of_range", "restart"]
for reason in reasons + ["etwas_neues"] {
    let item = MessageRules.presentation(for: ev("auto_dose_finished", ["aborted": .bool(true), "reason": .string(reason)]))
    check(item.title == "Düngergabe abgebrochen" && item.level == .notice, "Abbruch \(reason): \(item.title)")
    check(item.detail?.isEmpty == false && item.detail?.contains("_") == false && item.detail?.contains(reason) == false, "Abbruch \(reason): Klartext (\(item.detail ?? "nil"))")
}
check(MessageRules.presentation(for: ev("auto_dose_finished", ["aborted": .bool(true)])).title == "Düngergabe abgebrochen", "Abbruch ohne Grund")
for reason in ["sensor_error", "stale_value", "out_of_range", "ph_out_of_range", "alarm_active", "tank_empty", "pump_off", "wifi_lost",
               "not_calibrated", "rate_limit", "daily_limit", "etwas_neues"] {
    let event = ev("auto_dosing_blocked", ["reason": .string(reason)])
    let item = MessageRules.presentation(for: event)
    check(item.title.hasPrefix("Düngen pausiert") && !item.title.contains("_"), "Sperre \(reason): \(item.title)")
    check(MessagesRules.severity(of: event) == .hint, "Sperre \(reason): Hinweis (was dringend ist, meldet der Alarm)")
}
for type in ["auto_dose_started", "auto_dose_finished", "auto_dosing_blocked"] {
    check(MessagesRules.destination(of: ev(type)) == .care, "\(type) → Pflege")
}

// MARK: Speichern
let suite = UserDefaults(suiteName: "messages-tests-\(UUID().uuidString)")!
check(MessagesRules.load(from: suite) == .empty, "Nichts gespeichert: leer")
let saved = MessageReadState(readUntil: t0, readIDs: [a.id, b.id])
MessagesRules.save(saved, to: suite)
check(MessagesRules.load(from: suite) == saved, "Speichern und Laden: gleich")
suite.set(Data("kaputt".utf8), forKey: MessagesRules.storageKey)
check(MessagesRules.load(from: suite) == .empty, "Kaputte Daten: leer statt Absturz")

print(failures == 0 ? "OK: \(checks) Prüfungen" : "\(failures) FEHLER von \(checks) Prüfungen")
exit(failures == 0 ? 0 : 1)
