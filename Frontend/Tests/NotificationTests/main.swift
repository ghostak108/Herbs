import Foundation

// Test der Benachrichtigungs-Logik (NotificationRules). Aufruf: run-notification-tests.sh

var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let now = Date(timeIntervalSince1970: 1_800_000_000)
func alarm(_ code: String, _ sev: Severity = .warning, value: Double? = 7.9) -> Alarm {
    Alarm(code: code, severity: sev, sinceUtc: now, value: value, limit: 6.5)
}
func snap(_ alarms: [Alarm] = [], dosing: AutoDosingState? = nil, offline: TimeInterval? = nil) -> NotificationSnapshot {
    NotificationSnapshot(alarms: alarms, autoDosing: dosing, offlineSince: offline.map { now.addingTimeInterval(-$0) }, now: now)
}
func blocked(_ r: AutoDosingBlockReason) -> AutoDosingState {
    AutoDosingState(state: .blocked, reason: r, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 1.5)
}
let prefs = NotificationPrefs(enabled: true)
func act(_ s: NotificationSnapshot, _ p: NotificationPrefs = prefs) -> [AppNotification] { NotificationRules.active(s, prefs: p) }

// MARK: Auslöser
check(act(snap()).isEmpty, "ruhiger Zustand: nichts")
let tank = act(snap([alarm("level_empty", .critical, value: nil)]))
check(tank.count == 1 && tank[0].kind == .tankEmpty && tank[0].title == "Tank leer" && tank[0].critical, "Tank leer: eine, kritisch")
check(tank.first?.destination == .care, "Tank leer führt zu Pflege")
let ph = act(snap([alarm("ph_high")]))
check(ph.count == 1 && ph[0].kind == .alarm && ph[0].title == "pH-Wert zu hoch" && !ph[0].critical, "Warnung: normale Meldung")
check(act(snap([alarm("ph_high", .critical)])).first?.critical == true, "kritischer Alarm: timeSensitive")
check(act(snap([alarm("ph_high", .info)])).isEmpty, "Info-Alarm: keine Meldung")
check(act(snap(dosing: blocked(.pumpOff))).first?.kind == .dosingBlocked, "Düngen gesperrt (Pumpe aus): Meldung")
for r in [AutoDosingBlockReason.sensorError, .staleValue, .alarmActive, .tankEmpty, .rateLimit, .dailyLimit] {
    check(act(snap(dosing: blocked(r))).isEmpty, "Sperrgrund \(r.rawValue): keine Meldung (Fehler, Doppelung oder Routine)")
}
let idle = AutoDosingState(state: .idle, reason: nil, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 0)
check(act(snap(dosing: idle)).isEmpty, "Düngen bereit: nichts")

// Ein Vorgang, eine Meldung: leerer Tank meldet oft zugleich „Füllstand zu niedrig“ (im Simulator beobachtet)
check(act(snap([alarm("level_empty", .critical), alarm("level_pct_low")])).map(\.id) == ["tankEmpty"], "Tank leer + Füllstand niedrig: nur eine Meldung")
check(act(snap([alarm("level_pct_low")])).map(\.id) == ["alarm:level_pct_low"], "Füllstand niedrig allein: eigene Meldung")

// MARK: Offline
check(act(snap(offline: 9 * 60)).isEmpty, "9 Min offline: noch nichts (Schwelle 10)")
check(act(snap(offline: 10 * 60)).first?.kind == .deviceOffline, "10 Min offline: Meldung")
var five = prefs; five.offlineMinutes = 5
check(act(snap(offline: 6 * 60), five).count == 1, "Schwelle einstellbar")
check(act(snap(offline: 600)).first?.body.contains("10 Minuten") == true, "Offline-Text nennt die Schwelle")

// MARK: Ausschlüsse (keine Fehlermeldungen, keine vertraulichen Werte)
for code in ["sensor_error:ph", "sensor_error:ec_mS_cm", "sd_error", "time_not_set"] {
    check(act(snap([alarm(code, .critical)])).isEmpty, "Fehler \(code): keine Benachrichtigung")
}
let all = act(snap([alarm("level_empty", .critical), alarm("ph_high"), alarm("unbekannt_xyz")], dosing: blocked(.pumpOff), offline: 3600))
check(all.count == 5, "alle Arten zugleich")
for n in all {
    let text = n.title + " " + n.body
    check(!text.contains("7.9") && !text.contains("7,9") && !text.contains("6.5"), "\(n.id): keine Messwerte im Text")
    check(!text.contains("unbekannt_xyz") && !text.contains("_"), "\(n.id): kein Rohcode im Text")
    check(!text.lowercased().contains("fehler"), "\(n.id): kein Fehlertext")
}
check(all.first { $0.id == "alarm:unbekannt_xyz" }?.title == "Herbs meldet eine Warnung", "unbekannter Code: allgemeiner Titel")
check(all.filter(\.critical).map(\.id) == ["tankEmpty"], "timeSensitive nur kritisch (hier nur Tank)")

// MARK: Arten abwählbar (Q6b hängt Schalter daran)
var noTank = prefs; noTank.kinds.remove(.tankEmpty)
check(act(snap([alarm("level_empty", .critical)]), noTank).isEmpty, "Art abgewählt: keine Meldung")

// MARK: Entprellung
let a = act(snap([alarm("ph_high")]))
var p = NotificationRules.plan(active: a, delivered: [])
check(p.send.count == 1 && p.withdraw.isEmpty && p.delivered == ["alarm:ph_high"], "neuer Vorgang: eine Meldung")
p = NotificationRules.plan(active: a, delivered: p.delivered)
check(p.send.isEmpty && p.delivered == ["alarm:ph_high"], "gleicher Vorgang erneut: keine zweite Meldung")
p = NotificationRules.plan(active: [], delivered: p.delivered)
check(p.send.isEmpty && p.withdraw == ["alarm:ph_high"] && p.delivered.isEmpty, "Ursache weg: Meldung zurücknehmen, Merker leeren")
p = NotificationRules.plan(active: a, delivered: p.delivered)
check(p.send.count == 1, "Ursache kehrt wieder: wieder eine Meldung")
let two = act(snap([alarm("ph_high"), alarm("level_empty", .critical)]))
p = NotificationRules.plan(active: two, delivered: ["alarm:ph_high"])
check(p.send.map(\.id) == ["tankEmpty"] && p.delivered == ["alarm:ph_high", "tankEmpty"], "nur der neue Vorgang kommt dazu")
// Erinnerung bleibt: Öffnen der App ändert nichts am Plan (kein Zurücknehmen, solange die Ursache besteht)
p = NotificationRules.plan(active: two, delivered: p.delivered)
check(p.withdraw.isEmpty && p.send.isEmpty, "bestehende Meldungen bleiben, solange die Ursache besteht")

// MARK: Berechtigung
check(NotificationRules.shouldAskPermission(.notDetermined, userRequested: false) == false, "nie ungefragt beim Start")
check(NotificationRules.shouldAskPermission(.notDetermined, userRequested: true), "Schalter eingeschaltet: fragen")
check(!NotificationRules.shouldAskPermission(.denied, userRequested: true), "verweigert: nicht erneut fragen")
check(!NotificationRules.shouldAskPermission(.allowed, userRequested: true), "erlaubt: nicht fragen")
check(NotificationRules.canDeliver(.allowed, prefs: prefs), "Schalter an + erlaubt: zustellen")
check(!NotificationRules.canDeliver(.allowed, prefs: NotificationPrefs()), "Standard (Schalter aus): nichts zustellen")
check(!NotificationRules.canDeliver(.denied, prefs: prefs) && !NotificationRules.canDeliver(.notDetermined, prefs: prefs), "ohne Erlaubnis: nichts zustellen")
check(!NotificationPrefs().enabled, "Standard ist aus")

// MARK: Speichern
let suite = UserDefaults(suiteName: "notification-tests")!
suite.removePersistentDomain(forName: "notification-tests")
check(NotificationRules.loadPrefs(from: suite) == NotificationPrefs(), "leer: Standard")
var stored = prefs; stored.kinds = [.alarm]; stored.offlineMinutes = 30
NotificationRules.savePrefs(stored, to: suite)
check(NotificationRules.loadPrefs(from: suite) == stored, "Voreinstellungen: speichern und laden")
NotificationRules.saveDelivered(["tankEmpty", "alarm:ph_high"], to: suite)
check(NotificationRules.loadDelivered(from: suite) == ["tankEmpty", "alarm:ph_high"], "Merker: speichern und laden")
suite.removePersistentDomain(forName: "notification-tests")

// MARK: Koordinator mit Mock-Zustellweg
@MainActor final class MockCenter: NotificationDelivering {
    var status: NotificationAuthorization = .notDetermined
    var grantOnAsk = true
    var asked = 0
    var delivered: [AppNotification] = []
    var withdrawn: [String] = []
    func authorization() async -> NotificationAuthorization { status }
    func requestAuthorization() async -> Bool { asked += 1; status = grantOnAsk ? .allowed : .denied; return grantOnAsk }
    func deliver(_ n: AppNotification) async { delivered.append(n) }
    func withdraw(_ ids: [String]) async { withdrawn += ids }
    var onTap: ((String) -> Void)?
}
func freshDefaults() -> UserDefaults {
    let d = UserDefaults(suiteName: "notification-tests-2")!
    d.removePersistentDomain(forName: "notification-tests-2")
    return d
}
let tankAlarm = [alarm("level_empty", .critical)]

let mock = MockCenter()
let co = NotificationCoordinator(center: mock, defaults: freshDefaults())
await co.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
check(mock.delivered.isEmpty && mock.asked == 0, "Start ohne Schalter: nichts zugestellt, nie gefragt")
let granted = await co.setEnabled(true)
check(granted && co.prefs.enabled && mock.asked == 1, "Schalter an: einmal gefragt, erlaubt")
await co.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
check(mock.delivered.map(\.id) == ["tankEmpty"], "Tank leer: eine Meldung zugestellt")
await co.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(15))
check(mock.delivered.count == 1, "zweiter Durchlauf: keine Doppelung")
await co.evaluate(alarms: nil, autoDosing: nil, offline: false, now: now.addingTimeInterval(30))
check(mock.delivered.count == 1 && mock.withdrawn.isEmpty, "ohne Gerätedaten (Start): nichts zurückgenommen, nichts doppelt")
await co.evaluate(alarms: [], autoDosing: nil, offline: false, now: now.addingTimeInterval(45))
check(mock.withdrawn == ["tankEmpty"], "Ursache weg: Meldung zurückgenommen")
await co.evaluate(alarms: nil, autoDosing: nil, offline: true, now: now.addingTimeInterval(60))
await co.evaluate(alarms: nil, autoDosing: nil, offline: true, now: now.addingTimeInterval(60 + 9 * 60))
check(mock.delivered.count == 1, "offline unter der Schwelle: nichts")
await co.evaluate(alarms: nil, autoDosing: nil, offline: true, now: now.addingTimeInterval(60 + 10 * 60))
check(mock.delivered.last?.id == "deviceOffline", "offline nach 10 Min: eine Meldung (auch ohne Gerätedaten)")
await co.evaluate(alarms: nil, autoDosing: nil, offline: true, now: now.addingTimeInterval(60 + 20 * 60))
check(mock.delivered.count == 2, "offline bleibt: keine zweite Meldung")
await co.evaluate(alarms: [], autoDosing: nil, offline: false, now: now.addingTimeInterval(60 + 21 * 60))
check(mock.withdrawn.contains("deviceOffline"), "wieder erreichbar: Offline-Meldung zurückgenommen")
let off = await co.setEnabled(false)
check(off && !co.prefs.enabled, "Schalter aus")

// Verweigert: Schalter bleibt aus, App läuft weiter, nicht erneut gefragt
let denyMock = MockCenter(); denyMock.grantOnAsk = false
let co2 = NotificationCoordinator(center: denyMock, defaults: freshDefaults())
let ok2 = await co2.setEnabled(true)
check(!ok2 && !co2.prefs.enabled && denyMock.asked == 1, "verweigert: Schalter bleibt aus")
await co2.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
check(denyMock.delivered.isEmpty, "verweigert: nichts zugestellt, kein Absturz")
_ = await co2.setEnabled(true)
check(denyMock.asked == 1, "verweigert: iOS-Dialog nicht erneut")

// Neustart: Merker und Voreinstellungen bleiben, keine Doppelung
let d3 = freshDefaults()
let m3 = MockCenter(); m3.status = .allowed
let c3 = NotificationCoordinator(center: m3, defaults: d3)
_ = await c3.setEnabled(true)
await c3.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
let m4 = MockCenter(); m4.status = .allowed
let c4 = NotificationCoordinator(center: m4, defaults: d3)
check(c4.prefs.enabled, "Neustart: Schalter bleibt")
await c4.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(5))
check(m3.delivered.count == 1 && m4.delivered.isEmpty, "Neustart: Vorgang nicht erneut gemeldet")

// MARK: Erinnerungen (Abstand 30 Min, höchstens 3, bis die Ursache weg ist)
let remDefaults = freshDefaults()
let remMock = MockCenter(); remMock.status = .allowed
let rc = NotificationCoordinator(center: remMock, defaults: remDefaults)
_ = await rc.setEnabled(true)
await rc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
check(remMock.delivered.count == 1, "Erinnerung: erste Meldung")
await rc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(29 * 60))
check(remMock.delivered.count == 1, "Erinnerung: vor 30 Min keine")
await rc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(30 * 60))
check(remMock.delivered.count == 2 && remMock.delivered[1].id == "tankEmpty", "Erinnerung 1 nach 30 Min, gleiche ID (ersetzt)")
await rc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(45 * 60))
check(remMock.delivered.count == 2, "Erinnerung: Abstand zählt ab der letzten")
for i in 2...6 { await rc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(Double(i) * 30 * 60)) }
check(remMock.delivered.count == 4, "Erinnerung: Obergrenze 3 (1 Meldung + 3 Erinnerungen)")
// Neustart: Stand bleibt, Obergrenze gilt weiter
let rm2 = MockCenter(); rm2.status = .allowed
let rc2 = NotificationCoordinator(center: rm2, defaults: remDefaults)
await rc2.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(20 * 3600))
check(rm2.delivered.isEmpty, "Neustart: Obergrenze bleibt gespeichert")
// Ursache weg → Zähler zurück, bei Wiederkehr neue Meldung
await rc2.evaluate(alarms: [], autoDosing: nil, offline: false, now: now.addingTimeInterval(21 * 3600))
await rc2.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now.addingTimeInterval(22 * 3600))
check(rm2.delivered.count == 1 && rm2.withdrawn == ["tankEmpty"], "Ursache weg und wieder da: frische Meldung")
// Rohfunktionen
let rem0 = ["tankEmpty": NotificationReminder(count: 3, last: now)]
let activeTank = act(snap([alarm("level_empty", .critical, value: nil)]))
check(NotificationRules.dueReminders(active: activeTank, reminders: rem0, now: now.addingTimeInterval(86_400)).isEmpty, "dueReminders: Obergrenze")
check(NotificationRules.dueReminders(active: [], reminders: ["tankEmpty": NotificationReminder(count: 0, last: now)], now: now.addingTimeInterval(86_400)).isEmpty, "dueReminders: nur aktive")
check(NotificationRules.updatedReminders(rem0, active: [], sent: [], reminded: [], now: now).isEmpty, "updatedReminders: erledigte verschwinden")

// MARK: Ziel beim Antippen
check(NotificationRules.destination(forID: "tankEmpty") == .care, "Ziel Tank leer: Pflege")
check(NotificationRules.destination(forID: "dosingBlocked:tank_empty") == .care, "Ziel Düngen pausiert: Pflege")
check(NotificationRules.destination(forID: "deviceOffline") == .home, "Ziel offline: Start")
check(NotificationRules.destination(forID: "alarm:ph_high") == .history, "Ziel Messwert-Alarm: Verlauf")
check(NotificationRules.destination(forID: "alarm:unknown_code") == .home, "Ziel unbekannter Alarm: Start")
var opened: MessageDestination?
let tapMock = MockCenter()
let tapCo = NotificationCoordinator(center: tapMock, defaults: freshDefaults())
tapCo.open = { opened = $0 }
tapMock.onTap?("tankEmpty")
check(opened == .care, "Antippen: Coordinator öffnet Pflege")

// MARK: Voreinstellungen je Art und Offline-Schwelle
let kindMock = MockCenter(); kindMock.status = .allowed
let kc = NotificationCoordinator(center: kindMock, defaults: freshDefaults())
_ = await kc.setEnabled(true)
kc.update { $0.kinds.remove(.tankEmpty) }
await kc.evaluate(alarms: tankAlarm, autoDosing: nil, offline: false, now: now)
check(kindMock.delivered.isEmpty, "Art aus: Tank leer wird nicht gemeldet")
kc.update { $0.offlineMinutes = 5 }
await kc.evaluate(alarms: [], autoDosing: nil, offline: true, now: now)
await kc.evaluate(alarms: [], autoDosing: nil, offline: true, now: now.addingTimeInterval(4 * 60))
check(kindMock.delivered.isEmpty, "offline: unter 5 Minuten nichts")
await kc.evaluate(alarms: [], autoDosing: nil, offline: true, now: now.addingTimeInterval(5 * 60))
check(kindMock.delivered.map(\.id) == ["deviceOffline"] && kindMock.delivered[0].body.contains("5 Minuten"), "offline: Schwelle 5 Minuten greift")
check(NotificationRules.offlineMinuteChoices.contains(NotificationRules.defaultOfflineMinutes), "Standard-Schwelle ist wählbar")
check(NotificationRules.loadPrefs(from: freshDefaults()) == NotificationPrefs(), "Prefs: Standard nach frischem Start")
UserDefaults(suiteName: "notification-tests-2")!.removePersistentDomain(forName: "notification-tests-2")

print(failures == 0 ? "NotificationTests: \(checks) Prüfungen ok" : "NotificationTests: \(failures) FEHLER von \(checks)")
exit(failures == 0 ? 0 : 1)
