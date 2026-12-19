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
check(MessagesRules.destination(of: cleared("ph_low")) == .history, "pH wieder gut → Verlauf")
check(MessagesRules.destination(of: raised("sensor_error:ph")) == .home, "Sensorfehler → Start")
check(MessagesRules.destination(of: raised("lux_low")) == .home, "Licht → Start (kein Verlauf)")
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

// MARK: Sortierung und Gruppen
let ordered = MessagesRules.sorted(all)
check(ordered.map(\.id) == [d.id, a.id, b.id, c.id], "Sortierung: Wichtig (neu→alt), Hinweis, Info")
let tie1 = ev("failsafe_entered", at: 50), tie2 = ev("failsafe_left", at: 50)
check(MessagesRules.sorted([tie2, tie1]).map(\.id) == [tie1.id, tie2.id], "Gleiche Zeit: höhere Stufe zuerst")
check(MessagesRules.sorted([]).isEmpty, "Leere Liste")
let g0 = MessagesRules.groups(all, state: .empty)
check(g0.important.map(\.id) == [d.id, a.id], "Gruppe Wichtig: beide ungelesenen")
check(g0.others.map(\.id) == [c.id, b.id], "Weitere: neueste zuerst")
let g1 = MessagesRules.groups(all, state: MessagesRules.markRead(d, in: .empty))
check(g1.important.map(\.id) == [a.id], "Gelesene wichtige verlassen die Gruppe Wichtig")
check(g1.others.map(\.id) == [d.id, c.id, b.id], "… und stehen unter Weitere nach Zeit")
check(g1.important.count + g1.others.count == all.count, "Nichts geht verloren")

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
