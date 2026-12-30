import Foundation

// Test des Widgets (C83). Wichtigste Frage: Kann ein alter oder erfundener Wert je aktuell aussehen? Aufruf: run-widget-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let args = CommandLine.arguments
let fixtures = URL(fileURLWithPath: args[1]), project = URL(fileURLWithPath: args[2])
func load<T: Decodable>(_ type: T.Type, _ file: String) -> T {
    try! APICoding.decoder().decode(T.self, from: Data(contentsOf: fixtures.appendingPathComponent(file)))
}
let berlin = TimeZone(identifier: "Europe/Berlin")!
func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
let settings = load(DeviceSettings.self, "rest/settings.json")

func healthy() -> DeviceState {
    var s = load(DeviceState.self, "rest/state.json")
    s.alarms = []
    s.measurements.waterTempC = 20
    s.measurements.ecMsCm = 1.2
    s.measurements.levelPct = 78
    s.measurements.lux = 12000
    for m in [Metric.waterTempC, .ecMsCm, .levelPct, .lux] { s.sensorStatus[m] = .ok }
    return s
}
func summary(_ s: DeviceState, _ data: DataStatus = .current) -> HomeSummary {
    HomeRules.summary(state: s, thresholds: settings.thresholds, data: data)
}
let noon = at("2026-12-30T13:05:00Z")      // 14:05 in Berlin
func snap(_ s: DeviceState, simulated: Bool = false) -> WidgetSnapshot { WidgetSnapshot(summary(s), takenAt: noon, isSimulated: simulated) }
func face(_ s: WidgetSnapshot?, after seconds: TimeInterval) -> WidgetFace { WidgetRules.face(s, at: noon + seconds, timeZone: berlin) }

var emptyTank = healthy()
emptyTank.measurements.levelPct = 0
let good = snap(healthy()), action = snap(emptyTank)

// 1. Frisch
check(good.headline == "Alles gut" && good.detail == "Wasser genug · 20 °C", "gut: \(good.headline), \(good.detail ?? "-")")
check(good.values.count == 4 && good.values.first?.text == "genug", "vier Werte, Wasser zuerst: \(good.values.map(\.text))")
let f = face(good, after: 0)
check(f.phase == .fresh && f.level == .good && f.lines == ["Stand 14:05"] && f.inline.first == "Alles gut · 14:05", "frisch: \(f.lines) \(f.inline)")
let a = face(action, after: 60)
check(a.inline.last == "Wasser leer · 14:05" && a.headline == "Wasser nachfüllen" && a.level == .action && a.detail == "Der Tank ist leer", "handeln: \(a.headline), \(a.detail)")

// 2. Altersgrenze: genau eine Stunde
check(face(good, after: 3599).phase == .fresh && face(good, after: 3600).phase == .old, "grau genau nach 1 h")
for s in [good, action, snap(healthy(), simulated: true)] {
    let old = face(s, after: 3600)
    check(old.level == .unknown && old.mood == .unknown && old.values.allSatisfy { $0.level == .unknown } && old.symbol == "clock.fill",
          "alt: keine Ampelfarbe, Uhr statt Haken")
    check(old.headline == "Stand ist alt" && !old.inline.contains { $0.contains("gut") } && old.spoken.contains("Stand ist alt"), "alt heißt alt: \(old.inline)")
}
check(face(good, after: 3600).lines == ["zuletzt gut · 14:05"], "alt, war gut: \(face(good, after: 3600).lines)")
check(face(action, after: 3600).lines == ["zuletzt: Wasser nachfüllen", "Stand 14:05"], "alte Warnung bleibt lesbar: \(face(action, after: 3600).lines)")

// 3. Tageswechsel, auch über die Zeitumstellung
check(face(good, after: 24 * 3600).stand == "Stand gestern 14:05", "gestern: \(face(good, after: 24 * 3600).stand)")
check(face(good, after: 48 * 3600).stand == "Stand 30.12.", "danach das Datum: \(face(good, after: 48 * 3600).stand)")
check(WidgetRules.timeText(at("2026-10-24T21:30:00Z"), now: at("2026-10-25T22:30:00Z"), timeZone: berlin) == "gestern 23:30", "Winterzeit: 25-Stunden-Tag")
check(WidgetRules.timeText(at("2026-12-30T22:59:00Z"), now: at("2026-12-30T23:01:00Z"), timeZone: berlin) == "gestern 23:59", "kurz nach Mitternacht, noch frisch")

// 4. Timeline: Das Widget altert ohne App
let moments = WidgetRules.moments(good, now: noon, timeZone: berlin)
check(moments == [noon, noon + 3600, at("2026-12-30T23:00:00Z"), at("2026-12-31T23:00:00Z")], "Zeitpunkte: \(moments)")
for (m, next) in zip(moments, moments.dropFirst()) {      // zwischen zwei Einträgen ändert sich nichts mehr
    check(WidgetRules.face(good, at: m, timeZone: berlin) == WidgetRules.face(good, at: next - 1, timeZone: berlin), "Lücke in der Timeline ab \(m)")
}
check(WidgetRules.moments(good, now: noon + 90 * 86_400, timeZone: berlin).count == 1 && WidgetRules.moments(nil, now: noon).count == 1, "ganz alt oder leer: ein Eintrag")

// 5. Uhr verstellt: Alter unbekannt heißt alt
check(face(good, after: -30).phase == .fresh && face(good, after: -61).phase == .old, "Stand aus der Zukunft ist nicht frisch")

// 6. Ohne Gerät und simuliert
let none = face(nil, after: 0)
check(none.phase == .empty && none.level == .unknown && none.values.isEmpty && none.headline == "Noch kein Stand", "ohne Gerät")
for after in [0.0, 3600, 86_400] {
    let demo = face(snap(healthy(), simulated: true), after: after)
    check(demo.lines.contains { $0.hasPrefix("Simuliert") } && demo.stand.hasPrefix("Simuliert") && demo.inline.allSatisfy { $0.hasPrefix("Simuliert") }
          && demo.isSimulated && demo.spoken.contains("Simuliertes Gerät"), "simuliert steht überall dabei")
}

// 6b. Einzeilig: Jede Fassung nennt die Zeit, die kürzeste passt neben das Datum (gemessen: rund 19 Zeichen)
for s in [good, action, snap(healthy(), simulated: true)] {
    for after: TimeInterval in [0, 3600, 86_400, 172_800] {
        let f = face(s, after: after), time = WidgetRules.timeText(noon, now: noon + after, timeZone: berlin)
        check(f.inline.allSatisfy { $0.hasSuffix(time) }, "Zeit fehlt: \(f.inline)")
        check((f.inline.last?.count ?? 99) <= (s.isSimulated ? 25 : 19), "zu lang: \(f.inline.last ?? "-")")
    }
}
check(face(action, after: 3600).detail == "zuletzt: Wasser leer", "rechteckig alt: \(face(action, after: 3600).detail)")

// 7. Kurze Worte: jede bekannte Warnung passt ins kleine Widget
var states: [(String, DeviceState)] = []
for metric in Metric.allCases {
    for code in ["\(metric.rawValue)_low", "\(metric.rawValue)_high", "sensor_error:\(metric.rawValue)"] {
        for severity in [Severity.warning, .critical] {
            var s = healthy()
            s.alarms = [Alarm(code: code, severity: severity, sinceUtc: noon, value: nil, limit: nil)]
            states.append((code, s))
        }
    }
    for status in [SensorStatus.error, .missing, .stale, .outOfRange] {
        var s = healthy(); s.sensorStatus[metric] = status; states.append(("\(metric.rawValue) \(status)", s))
    }
    for value in [-50.0, 0.01, 99, 1e5] {
        var s = healthy()
        switch metric {
        case .airTempC: s.measurements.airTempC = value
        case .airHumidityPct: s.measurements.airHumidityPct = value
        case .lux: s.measurements.lux = value
        case .waterTempC: s.measurements.waterTempC = value
        case .ecMsCm: s.measurements.ecMsCm = value
        case .ph: s.measurements.ph = value
        case .levelPct: s.measurements.levelPct = value
        case .airPressureHpa, .waterLevelPct: continue
        }
        s.sensorStatus[metric] = .ok
        states.append(("\(metric.rawValue)=\(value)", s))
    }
}
for code in ["level_empty", "dosing_limit_reached", "sd_error", "time_not_set", "failsafe_active", "etwas_neues"] {
    var s = healthy()
    s.alarms = [Alarm(code: code, severity: .critical, sinceUtc: noon, value: nil, limit: nil)]
    states.append((code, s))
}
for reason in AutoDosingBlockReason.allCases {
    let item = HomeSummary(level: .notice, headline: AutoDosingRules.shortTitle(reason), hint: nil, cards: [], items: [])
    check(WidgetWords.headline(item).count <= WidgetRules.maxHeadline, "zu lang: \(WidgetWords.headline(item))")
}
for headline in ["Wasserstand unklar: Die Pumpe ist aus", "Die Pumpe ist pausiert", "Kein Zeitplan aktiv", "Düngen noch nicht eingerichtet", "Notprogramm läuft"] {
    let short = WidgetWords.headline(HomeSummary(level: .notice, headline: headline, hint: nil, cards: [], items: []))
    check(short.count <= WidgetRules.maxHeadline, "zu lang: \(short)")
}
for (name, s) in states {
    let full = summary(s), w = snap(s)
    check(w.headline.count <= WidgetRules.maxHeadline, "\(name): zu lang „\(w.headline)“ (\(w.headline.count))")
    check(w.short.count <= WidgetRules.maxShort && !w.headline.contains(": ") && (w.short == "Alles gut") == (full.level == .good), "\(name): kurz „\(w.short)“, „\(w.headline)“")
    check((w.headline == "Alles gut") == (full.level == .good), "\(name): „\(w.headline)“ passt nicht zu Stufe \(full.level)")
    check(w.values.count <= 4 && (w.detail?.count ?? 0) <= 28, "\(name): \(w.detail ?? "-")")
    // Der auffälligste Wert hat immer einen Platz.
    if let worst = HomeRules.attention(full.cards).first { check(w.values.contains { $0.id == worst.id }, "\(name): \(worst.id) fehlt") }
}

// 8. Schreibregel: sofort bei neuer Aussage, sonst sparsam
func later(_ s: WidgetSnapshot, _ seconds: TimeInterval) -> WidgetSnapshot { var n = s; n.takenAt += seconds; return n }
var warmer = later(good, 10); warmer.values[2].text = "21 °C"
check(WidgetWrites.isDue(old: nil, new: good, leaving: false), "erster Stand")
check(WidgetWrites.isDue(old: good, new: later(action, 2), leaving: false), "neue Aussage sofort")
check(!WidgetWrites.isDue(old: good, new: later(good, 2), leaving: false), "nichts Neues: nicht schreiben")
check(!WidgetWrites.isDue(old: good, new: warmer, leaving: false), "Wert schwankt: nicht öfter als jede Minute")
warmer.takenAt = noon + 60
check(WidgetWrites.isDue(old: good, new: warmer, leaving: false), "Wert neu nach 1 min")
check(WidgetWrites.isDue(old: good, new: later(good, 300), leaving: false) && !WidgetWrites.isDue(old: good, new: later(good, 299), leaving: false), "Uhrzeit alle 5 min")
check(WidgetWrites.isDue(old: good, new: later(good, 60), leaving: true) && !WidgetWrites.isDue(old: good, new: later(good, 20), leaving: true), "beim Verlassen")
check(WidgetWrites.isDue(old: good, new: later(good, -500), leaving: false), "Uhr zurückgestellt")

// 9. Gerätewechsel
let demo = snap(healthy(), simulated: true)
check(!WidgetWrites.keeps(good, link: .notSetUp), "ohne Einrichtung kein Stand")
check(WidgetWrites.keeps(good, link: .failed("")) && WidgetWrites.keeps(good, link: .localNetworkDenied), "nicht gefunden: letzter Stand bleibt")
check(!WidgetWrites.keeps(demo, link: .failed("")) && WidgetWrites.keeps(demo, link: .mock) && WidgetWrites.keeps(demo, link: .searching), "Erfundenes nur beim simulierten Gerät")

// 10. Datei: hin und zurück, kaputt heißt leer
let folder = FileManager.default.temporaryDirectory.appending(path: "widget-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let store = WidgetStore(url: folder.appending(path: "widget.json"))
check(store.load() == nil && store.save(good) && store.load() == good, "speichern und lesen")
let text = try! String(contentsOf: store.url!, encoding: .utf8).lowercased()
for word in ["token", "pin", "192.", "hydro.local", "hydro-", "device"] { check(!text.contains(word), "Datei enthält „\(word)“") }
try! Data("kaputt".utf8).write(to: store.url!)
check(store.load() == nil, "unlesbar = kein Stand")
store.save(good); store.clear()
check(store.load() == nil && !WidgetStore(url: nil).save(good), "löschen, ohne Ordner nichts")

// 11. Links
for link in WidgetLink.allCases {
    check(WidgetLink(link.url) == link, "Link \(link)")
    check(link.section(for: .standard) == .home && link.section(for: .developer) == .dashboard, "Tab zu \(link)")
}
for bad in ["https://start", "herbs-widget://pumpe", "herbs-widget:start"] { check(WidgetLink(URL(string: bad)!) == nil, "fremde Adresse \(bad)") }

// 12. Projekt: beide Ziele nutzen dieselbe App Group, das Schema ist nicht angemeldet, der Hintergrund ist erlaubt
func read(_ path: String) -> String { (try? String(contentsOf: project.appending(path: path), encoding: .utf8)) ?? "" }
for file in ["HydroApp/HydroApp-iOS.entitlements", "HerbsWidget/HerbsWidget.entitlements"] { check(read(file).contains("<string>\(WidgetStore.appGroup)</string>"), "App Group in \(file)") }
let info = read("HydroApp/Info.plist")
check(!info.contains("CFBundleURLTypes"), "Schema nicht angemeldet")
check(read("HydroApp/Widget/WidgetSync.swift").contains("\"de.noahsaenger.hydroapp.refresh\"") && info.contains("<string>de.noahsaenger.hydroapp.refresh</string>"), "Kennung der Hintergrundaufgabe")
for word in ["URLSession", "NWConnection", "UserDefaults", "TokenStore"] {
    for file in ["HerbsWidget", "HomeWidgets", "LockWidgets"] { check(!read("HerbsWidget/\(file).swift").contains(word), "\(file) nutzt \(word)") }
}

print("Widget: \(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
