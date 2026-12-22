import Foundation

// Test der Klartext-Ableitung für „Meine Pflanzen“ (HomeRules). Aufruf: run-home-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let dir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Frontend/Fixtures")
func load<T: Decodable>(_ type: T.Type, _ file: String) -> T {
    let data = try! Data(contentsOf: dir.appendingPathComponent(file))
    return try! APICoding.decoder().decode(T.self, from: data)
}

let settings = load(DeviceSettings.self, "rest/settings.json")
let thresholds = settings.thresholds

/// Gesunder Ausgangszustand: Fixture ohne Alarme, alle Sensoren ok (pH nicht verbaut).
func healthy() -> DeviceState {
    var s = load(DeviceState.self, "rest/state.json")
    s.alarms = []
    s.measurements.waterTempC = 21
    s.measurements.ecMsCm = 1.2
    s.measurements.levelPct = 78
    s.measurements.lux = 12000
    s.sensorStatus[.waterTempC] = .ok
    s.sensorStatus[.ecMsCm] = .ok
    s.sensorStatus[.levelPct] = .ok
    s.sensorStatus[.lux] = .ok
    return s
}
func sum(_ s: DeviceState, data: DataStatus = .current, th: MetricMap<Threshold>? = thresholds) -> HomeSummary {
    HomeRules.summary(state: s, thresholds: th, data: data)
}
func card(_ r: HomeSummary, _ m: Metric) -> HomeCard? { r.cards.first { $0.id == m.rawValue } }
func alarm(_ code: String, _ sev: Severity = .warning) -> Alarm {
    Alarm(code: code, severity: sev, sinceUtc: Date(timeIntervalSince1970: 1_800_000_000), value: nil, limit: nil)
}

// 1. Alles gut
let ok = sum(healthy())
check(ok.level == .good && ok.headline == HomeRules.goodHeadline && ok.items.isEmpty, "alles gut: \(ok.headline)")
check(ok.cards.map(\.id) == ["level_pct", "ec_mS_cm", "water_temp_C", "air_temp_C", "lux"], "Karten ohne pH (Luft und Licht mit Sensor): \(ok.cards.map(\.id))")
check(card(ok, .levelPct)?.word == "genug" && card(ok, .levelPct)?.valueText == nil, "Wasser genug, ohne Prozentzahl")
check(card(ok, .levelPct)?.statement == "Der Tank ist gut gefüllt.", "Wasser genug: Aussage statt Zahl")
check(HomeRules.opensHistory(cardID: "ec_mS_cm") && HomeRules.opensHistory(cardID: "water_temp_C") && HomeRules.opensHistory(cardID: "ph")
      && HomeRules.opensHistory(cardID: "air_temp_C") && HomeRules.opensHistory(cardID: "lux")
      && !HomeRules.opensHistory(cardID: "level_pct"), "Q4b: Tippen öffnet Verlauf nur bei Karten mit Kurve")
check(PhRules.caption(.inRange) == "Der Säuregrad passt." && !PhRules.caption(.tooAcidic).contains("Marker"), "Q4b: pH-Satz kurz")
check(card(ok, .ecMsCm)?.word == "gut", "Nährstoffe gut")
check(card(ok, .waterTempC)?.word == "angenehm" && card(ok, .waterTempC)?.valueText == "21 °C", "Wassertemperatur: \(card(ok, .waterTempC)?.valueText ?? "-")")
check(ok.cards.allSatisfy { $0.level == .good && $0.hint == nil }, "gute Karten ohne Hinweis")
check(sum(healthy(), th: nil).level == .good, "ohne geladene Einstellungen")

// 2. pH nicht verbaut: keine Karte; verbaut: Karte
check(card(ok, .ph) == nil, "pH nil: keine Karte")
var withPh = healthy(); withPh.measurements.ph = 6.0; withPh.sensorStatus[.ph] = .ok
check(card(sum(withPh), .ph)?.word == "passt", "pH verbaut: passt")
withPh.measurements.ph = 4.0; withPh.alarms = [alarm("ph_low")]
let phLow = card(sum(withPh), .ph)
check(phLow?.word == "zu sauer" && phLow?.level == .notice && phLow?.hint != nil, "pH zu niedrig: \(phLow?.word ?? "-")")

// 3. Wasser
var water = healthy(); water.measurements.levelPct = 10
let low = sum(water)
check(card(low, .levelPct)?.word == "zu wenig" && card(low, .levelPct)?.level == .action, "Füllstand 10 %: zu wenig")
check(low.level == .action && low.headline == "Bitte Wasser nachfüllen", "Überschrift Wasser: \(low.headline)")
check(low.hint?.contains("Fülle Wasser nach") == true, "Handlungshinweis Wasser")
var empty = healthy(); empty.measurements.levelPct = 0; empty.alarms = [alarm("level_empty", .critical)]
let emptySum = sum(empty)
check(card(emptySum, .levelPct)?.word == "leer" && emptySum.headline == "Bitte Wasser nachfüllen", "level_empty: leer")
check(emptySum.hint?.contains("Pumpe") == true, "level_empty erklärt die Pumpe")
check(emptySum.items.count == 1, "level_empty zählt nicht doppelt: \(emptySum.items.count)")
var floatOk = healthy(); floatOk.measurements.levelPct = 100
check(card(sum(floatOk), .levelPct)?.word == "genug", "Schwimmer oben: genug")
var floatLow = healthy(); floatLow.measurements.levelPct = 0
check(card(sum(floatLow), .levelPct)?.word == "leer", "Schwimmer unten ohne Alarm: leer")

// 4. Nährstoffe, Temperatur, Licht (Alarme und Grenzwerte)
var ecLow = healthy(); ecLow.alarms = [alarm("ec_mS_cm_low")]; ecLow.measurements.ecMsCm = 0.5
check(card(sum(ecLow), .ecMsCm)?.word == "zu wenig Dünger" && card(sum(ecLow), .ecMsCm)?.hint == "Gib etwas Dünger dazu.", "EC zu niedrig")
var ecHigh = healthy(); ecHigh.alarms = [alarm("ec_mS_cm_high")]; ecHigh.measurements.ecMsCm = 3.5
check(card(sum(ecHigh), .ecMsCm)?.word == "zu viel Dünger", "EC zu hoch")
let fixtureAlarm = load(DeviceState.self, "rest/state.json")   // water_temp_C_high, 26,4 °C
let hot = sum(fixtureAlarm)
check(card(hot, .waterTempC)?.word == "zu warm" && card(hot, .waterTempC)?.level == .notice, "Wasser zu warm (Fixture)")
check(hot.level == .notice && hot.headline == "Wassertemperatur: zu warm", "Überschrift zu warm: \(hot.headline)")
var cold = healthy(); cold.measurements.waterTempC = 5
check(card(sum(cold), .waterTempC)?.word == "zu kalt", "Wassertemperatur unter Grenzwert ohne Alarm")
var dark = healthy(); dark.measurements.lux = 10
check(card(sum(dark), .lux)?.word == "gerade dunkel" && card(sum(dark), .lux)?.level == .good, "Licht 10 lx ohne Alarm: gerade dunkel, kein Problem")
check(card(ok, .lux)?.word == "hell", "Licht 12000 lx: hell")
var darkAlarm = healthy(); darkAlarm.measurements.lux = 10; darkAlarm.alarms = [alarm("lux_low")]
check(card(sum(darkAlarm), .lux)?.word == "zu dunkel", "Licht zu dunkel per Alarm")
var critTemp = healthy(); critTemp.measurements.waterTempC = 35; critTemp.alarms = [alarm("water_temp_C_high", .critical)]
check(sum(critTemp).level == .action, "kritischer Temperaturalarm: handeln")

// 5. Licht nur, wenn ein Sensor da ist
var noLux = healthy(); noLux.sensorStatus[.lux] = .notInstalled; noLux.measurements.lux = nil
check(card(sum(noLux), .lux) == nil && sum(noLux).level == .good, "Licht nicht verbaut: keine Karte, trotzdem gut")
var luxUnknown = healthy(); luxUnknown.measurements.lux = nil; luxUnknown.sensorStatus[.lux] = nil
check(card(sum(luxUnknown), .lux) == nil, "Licht ohne jede Angabe: keine Karte")

// 6. Fehlende, defekte, veraltete Werte: nie „gut“
var err = healthy(); err.sensorStatus[.ecMsCm] = .error; err.measurements.ecMsCm = nil; err.alarms = [alarm("sensor_error:ec_mS_cm")]
let errSum = sum(err)
check(card(errSum, .ecMsCm)?.word == "keine Messung" && card(errSum, .ecMsCm)?.level == .unknown, "Sensorfehler: keine Messung")
check(errSum.level == .notice && errSum.headline == "Nährstoffe: keine Messung", "Sensorfehler: Hinweis, kein Alarm: \(errSum.headline)")
check(errSum.items.count == 1, "Sensorfehler-Alarm wird nicht doppelt gezählt")
var missing = healthy(); missing.sensorStatus[.waterTempC] = .missing; missing.measurements.waterTempC = nil
check(card(sum(missing), .waterTempC)?.word == "keine Messung", "Sensor missing")
var noValue = healthy(); noValue.measurements.waterTempC = nil
check(card(sum(noValue), .waterTempC)?.level == .unknown, "Status ok, aber Wert nil")
var stale = healthy(); stale.sensorStatus[.waterTempC] = .stale
let staleCard = card(sum(stale), .waterTempC)
check(staleCard?.word == "nicht aktuell" && staleCard?.level == .notice && staleCard?.valueText == "21 °C", "stale: Wert mit Warnung")
var sensorErrNoCard = healthy(); sensorErrNoCard.sensorStatus[.airTempC] = .error; sensorErrNoCard.sensorStatus[.airHumidityPct] = .error
sensorErrNoCard.measurements.airTempC = nil; sensorErrNoCard.measurements.airHumidityPct = nil; sensorErrNoCard.alarms = [alarm("sensor_error:air_temp_C")]
check(sum(sensorErrNoCard).headline == "Luft: keine Messung" && sum(sensorErrNoCard).items.count == 1, "Klimasensor-Ausfall steht in der Karte „Luft“: \(sum(sensorErrNoCard).headline)")

// 7. Alarme ohne Karte
func general(_ code: String, _ sev: Severity = .warning) -> HomeSummary { var s = healthy(); s.alarms = [alarm(code, sev)]; return sum(s) }
check(general("dosing_limit_reached").headline == "Heute wurde genug Dünger gegeben" && general("dosing_limit_reached").level == .notice, "dosing_limit_reached")
check(general("sd_error").headline.contains("Speicherkarte"), "sd_error")
check(general("time_not_set").headline == "Die Uhrzeit fehlt", "time_not_set")
check(general("failsafe_active", .critical).level == .action, "failsafe_active: handeln")
check(general("air_temp_C_high").headline == "Luft: zu warm", "Luft zu warm")
check(general("air_temp_C_low").headline == "Luft: zu kalt", "Luft zu kalt")
check(general("air_humidity_pct_high").headline == "Luft: zu feucht", "Luft feucht")
check(general("air_humidity_pct_low").headline == "Luft: zu trocken", "Luft trocken")
let unknownCode = general("etwas_neues")
check(unknownCode.headline == "Das Gerät meldet eine Warnung" && unknownCode.level == .notice, "unbekannter Code: \(unknownCode.headline)")
check(general("etwas_neues", .critical).level == .action, "unbekannter kritischer Code")
var twice = healthy(); twice.alarms = [alarm("sd_error"), alarm("sd_error")]
check(sum(twice).items.count == 1, "gleicher Alarm nur einmal")

// 8. Mehrere Probleme: das dringendste gewinnt, Reihenfolge stabil
var multi = healthy(); multi.measurements.waterTempC = 28; multi.alarms = [alarm("water_temp_C_high"), alarm("sd_error")]; multi.measurements.levelPct = 5
let multiSum = sum(multi)
check(multiSum.headline == "Bitte Wasser nachfüllen" && multiSum.level == .action, "dringendstes zuerst: \(multiSum.headline)")
check(multiSum.items.count == 3 && multiSum.items.first?.level == .action, "alle Punkte gelistet: \(multiSum.items.count)")

check(multiSum.items.filter { $0.cardID == nil }.count == 1 && multiSum.items.filter { $0.cardID != nil }.count == 2, "cardID: nur der Alarm ohne Karte hat keine")

// 9. Offline: unbekannt, nie „gut“; mit Problemen bleiben sie in der Liste
let off = sum(healthy(), data: .offline)
check(off.level == .unknown && off.headline == HomeRules.offlineHeadline, "offline: \(off.headline)")
let offProblem = sum(water, data: .offline)
check(offProblem.level == .unknown && offProblem.items.count == 1, "offline mit Problem")
// Alte Werte nie „gut“, egal warum sie alt sind (C03).
for data in DataStatus.allCases where data != .current {
    let old = sum(healthy(), data: data)
    check(old.level == .unknown && old.headline != HomeRules.goodHeadline && old.hint != nil, "\(data): \(old.headline)")
    check(!old.cards.contains { $0.level == .good } && old.cards.allSatisfy { $0.word.hasPrefix("zuletzt ") }, "\(data): keine Karte grün")
    let warned = sum(water, data: data)
    check(warned.cards.contains { $0.level == .action || $0.level == .notice }, "\(data): Warnung bleibt Warnung")
}
let okTile = TileAssessor.assess(metric: .waterTempC, value: 20, status: .ok, threshold: nil, alarms: [])
let warmTile = TileAssessor.assess(metric: .waterTempC, value: 30, status: .ok, threshold: Threshold(min: nil, max: 26), alarms: [])
check(okTile.asOf(.current).looksGood && okTile.note == "in Ordnung", "Kachel frisch: grün")
for data in DataStatus.allCases where data != .current {
    check(!okTile.asOf(data).looksGood && okTile.asOf(data).note == "zuletzt in Ordnung", "Kachel \(data): nicht grün")
    check(warmTile.asOf(data).level == .warning && warmTile.asOf(data).note.hasPrefix("zuletzt über"), "Kachel \(data): Warnung bleibt")
}
check(Set(DataStatus.allCases.compactMap { HomeRules.notCurrent($0)?.headline }).count == 4, "Jede Ursache hat eine eigene Aussage")

// 10. Fixture state_degraded.json stürzt nicht und ist nicht „gut“
let degraded = sum(load(DeviceState.self, "rest/state_degraded.json"))
check(degraded.level != .good, "state_degraded nicht gut: \(degraded.headline)")

// 11. Sprache: keine Fachbegriffe in Überschriften und Statuswörtern der Standardansicht
let allCards = ok.cards + low.cards + sum(ecLow).cards + sum(ecHigh).cards + hot.cards
let allTexts = allCards.flatMap { [$0.title, $0.word] + ($0.hint.map { [$0] } ?? []) }
check(!allTexts.contains { $0.contains("EC") || $0.contains("TDS") || $0.contains("mS/cm") }, "keine Fachbegriffe EC/TDS in Karten")

// 12. Säuregrad (13d): grüner Bereich = ph_guard (Vorrang) oder Grenzwert, Skala, Klartext, Verlauf
var phState = healthy(); phState.measurements.ph = 6.0; phState.sensorStatus[.ph] = .ok
let guardBand = PhGuard(min: 5.0, max: 7.0)
func phCard(_ s: DeviceState, guardBand g: PhGuard?) -> HomeCard? {
    card(HomeRules.summary(state: s, thresholds: thresholds, data: .current, phGuard: g), .ph)
}
check(phCard(phState, guardBand: guardBand)?.word == "passt", "pH 6,0 in 5-7: passt")
phState.measurements.ph = 4.5
let acidic = phCard(phState, guardBand: guardBand)
check(acidic?.word == "zu sauer" && acidic?.level == .notice && acidic?.hint != nil, "pH 4,5 unter ph_guard: zu sauer")
phState.measurements.ph = 7.5
check(phCard(phState, guardBand: guardBand)?.word == "zu basisch", "pH 7,5 über ph_guard: zu basisch")
check(phCard(phState, guardBand: nil)?.word == "passt", "ohne ph_guard und ohne Grenzwert: nur beschreiben")
check(PhRules.band(phGuard: guardBand, threshold: Threshold(min: 1, max: 2))?.lo == 5.0, "ph_guard hat Vorrang vor Grenzwert")
check(PhRules.band(phGuard: nil, threshold: Threshold(min: 5.5, max: nil))?.lo == 5.5 && PhRules.band(phGuard: PhGuard(min: nil, max: nil), threshold: nil) == nil, "Rückfall auf Grenzwert, sonst kein Band")
let g1 = PhRules.gauge(value: 6.5, phGuard: guardBand, threshold: nil)
check(g1?.position == 0.5 && g1?.bandLo == 0.2 && g1?.bandHi == 0.6 && g1?.verdict == .inRange, "Skala 4-9: 6,5 liegt in der Mitte, Band 0,2-0,6")
check(PhRules.gauge(value: 2.0, phGuard: nil, threshold: nil)?.position == 0 && PhRules.gauge(value: 12, phGuard: nil, threshold: nil)?.position == 1, "Werte außerhalb stoßen am Rand an")
check(PhRules.gauge(value: nil, phGuard: guardBand, threshold: nil) == nil && PhRules.gauge(value: .nan, phGuard: guardBand, threshold: nil) == nil, "kein Wert/NaN: keine Skala")
check(PhRules.gauge(value: 8, phGuard: PhGuard(min: 5, max: nil), threshold: nil)?.bandHi == nil, "offene Seite: kein bandHi")
check(PhRules.gauge(value: 3, phGuard: guardBand, threshold: nil)?.verdict == .tooAcidic && PhRules.gauge(value: 9.5, phGuard: guardBand, threshold: nil)?.verdict == .tooBasic, "Urteil auch außerhalb der Skala")
check(PhRules.caption(.tooAcidic).contains("zu sauer") && PhRules.caption(.noRange).contains("basisch"), "Klartext unter der Skala")
check(PhRules.isInstalled(.ok) && PhRules.isInstalled(.stale) && !PhRules.isInstalled(.notInstalled) && !PhRules.isInstalled(nil) && !PhRules.isInstalled(.unknown), "pH-Sensor vorhanden?")
check(SimpleHistoryRules.metrics(sensors: nil) == [.ecMsCm, .waterTempC], "Verlauf: ohne Sensorangaben nur die zwei festen Kurven")
var onlyPh = MetricMap<SensorStatus>(); onlyPh[.ph] = .ok
check(SimpleHistoryRules.metrics(sensors: onlyPh) == [.ecMsCm, .waterTempC, .ph], "Verlauf: pH als dritte Kurve nur mit Sensor")
let phTh = SimpleHistoryRules.threshold(for: .ph, thresholds: thresholds, phGuard: guardBand)
check(phTh?.min == 5.0 && phTh?.max == 7.0 && SimpleHistoryRules.threshold(for: .ecMsCm, thresholds: thresholds, phGuard: guardBand) == thresholds[.ecMsCm], "Verlauf: Band aus ph_guard, andere Kurven unverändert")
check(SimpleHistoryRules.sentence(for: .ph, verdict: SimpleHistoryRules.verdict(value: 4.2, threshold: phTh)) == "Zuletzt zu sauer." && SimpleHistoryRules.sentence(for: .ph, verdict: .above) == "Zuletzt zu basisch.", "Verlauf: pH-Sätze")

check(SimpleHistoryRules.legend(for: .ecMsCm, comfort: (1.0, 2.4)) == "Grenzen: oben zu viel, unten zu wenig", "Verlauf: Legende Nährstoffe")
check(SimpleHistoryRules.legend(for: .waterTempC, comfort: (18, 26)) == "Grenzen: oben zu warm, unten zu kalt" && SimpleHistoryRules.legend(for: .ph, comfort: (5.0, 7.0))?.contains("zu basisch") == true, "Verlauf: Legende Temperatur und pH")
check(SimpleHistoryRules.legend(for: .waterTempC, comfort: (nil, 26)) == "Grenze: darüber ist es zu warm" && SimpleHistoryRules.legend(for: .ecMsCm, comfort: (1.0, nil)) == "Grenze: darunter ist es zu wenig" && SimpleHistoryRules.legend(for: .ecMsCm, comfort: nil) == nil, "Verlauf: Legende mit einer oder ohne Grenze")
check(SimpleHistoryRules.plainValue(21.4, for: .waterTempC) == "21 °C" && SimpleHistoryRules.plainValue(1.58, for: .ecMsCm).contains("mS/cm"), "Verlauf: Wert in Alltagsschreibweise")
check(HomeRules.goodHeadline == "Deinen Kräutern geht es gut", "Hauptaussage spricht von Kräutern")

// M2: Klima und Licht sichtbar (nur mit gemeldetem Sensor)
do {
    let ok = healthy()
    check(card(sum(ok), .airTempC)?.title == "Luft" && card(sum(ok), .airTempC)?.word == "angenehm", "Luft: Karte mit Sensor, angenehm")
    check(card(sum(ok), .airTempC)?.valueText?.contains("°C") == true && card(sum(ok), .airTempC)?.valueText?.contains("%") == true, "Luft: Wert zeigt Temperatur und Feuchte")
    var noAir = healthy(); noAir.sensorStatus[.airTempC] = .notInstalled; noAir.sensorStatus[.airHumidityPct] = .notInstalled
    noAir.measurements.airTempC = nil; noAir.measurements.airHumidityPct = nil
    check(card(sum(noAir), .airTempC) == nil && sum(noAir).level == .good, "Luft nicht verbaut: keine Karte, trotzdem gut")
    var noAirStatus = healthy(); noAirStatus.sensorStatus[.airTempC] = nil; noAirStatus.sensorStatus[.airHumidityPct] = nil
    check(card(sum(noAirStatus), .airTempC) == nil, "Luft ohne Sensorangabe (älteres Gerät): keine Karte")
    var warm = healthy(); warm.alarms = [alarm("air_temp_C_high")]
    check(card(sum(warm), .airTempC)?.word == "zu warm" && card(sum(warm), .airTempC)?.level == .notice, "Luft zu warm per Alarm")
    check(sum(warm).items.count == 1 && sum(warm).headline == "Luft: zu warm", "Luftalarm wird nicht doppelt gezählt: \(sum(warm).headline)")
    var dry = healthy(); dry.alarms = [alarm("air_humidity_pct_low")]
    check(card(sum(dry), .airTempC)?.word == "zu trocken" && sum(dry).items.count == 1, "Luft zu trocken per Alarm, Karte deckt Feuchte ab")
    var both = healthy(); both.alarms = [alarm("air_temp_C_high"), alarm("air_humidity_pct_low")]
    check(card(sum(both), .airTempC)?.word == "zu warm und zu trocken", "Luft: beide Probleme in einer Karte")
    var failAir = healthy(); failAir.sensorStatus[.airTempC] = .error; failAir.sensorStatus[.airHumidityPct] = .error
    failAir.measurements.airTempC = nil; failAir.measurements.airHumidityPct = nil
    check(card(sum(failAir), .airTempC)?.word == "keine Messung" && card(sum(failAir), .airTempC)?.level == .unknown, "Luft: Ausfall bleibt sichtbar")
    var half = healthy(); half.sensorStatus[.airHumidityPct] = .error; half.measurements.airHumidityPct = nil; half.alarms = [alarm("sensor_error:air_humidity_pct")]
    check(card(sum(half), .airTempC)?.word == "ein Wert fehlt" && sum(half).level == .notice, "Luft: fehlt nur ein Wert, Hinweis statt Stille")
    var lightOff = healthy(); lightOff.sensorStatus[.lux] = .notInstalled; lightOff.measurements.lux = nil
    check(card(sum(lightOff), .lux) == nil, "Licht nicht verbaut: keine Karte")
    // Verlauf und Karten bleiben deckungsgleich
    var all = MetricMap<SensorStatus>(); all[.ph] = .ok; all[.airTempC] = .ok; all[.airHumidityPct] = .ok; all[.lux] = .ok
    check(SimpleHistoryRules.metrics(sensors: all) == [.ecMsCm, .waterTempC, .ph, .airTempC, .airHumidityPct, .lux], "Verlauf: alle Kurven mit allen Sensoren")
    var climateOnly = MetricMap<SensorStatus>(); climateOnly[.airTempC] = .ok; climateOnly[.airHumidityPct] = .ok; climateOnly[.lux] = .notInstalled
    check(SimpleHistoryRules.metrics(sensors: climateOnly) == [.ecMsCm, .waterTempC, .airTempC, .airHumidityPct], "Verlauf: Licht nicht verbaut, keine Lichtkurve")
    for m in SimpleHistoryRules.metrics(sensors: all) {
        let cardID = m == .airHumidityPct ? Metric.airTempC.rawValue : m.rawValue   // die Karte „Luft“ trägt die ID der Lufttemperatur
        check(HomeRules.opensHistory(cardID: cardID), "Karte \(cardID) öffnet den Verlauf (\(m.rawValue) hat eine Kurve)")
    }
    check(!HomeRules.opensHistory(cardID: Metric.levelPct.rawValue), "Wasser hat keine Kurve")
    check(SimpleHistoryRules.sentence(for: .airHumidityPct, verdict: .below) == "Zuletzt zu trocken." && SimpleHistoryRules.sentence(for: .lux, verdict: .below) == "Zuletzt zu dunkel.", "Verlauf: Sätze für Luft und Licht")
    check(SimpleHistoryRules.legend(for: .airHumidityPct, comfort: (30, 85)) == "Grenzen: oben zu feucht, unten zu trocken", "Verlauf: Legende Luftfeuchte")
    check(SimpleHistoryRules.plainValue(21.4, for: .airTempC) == "21 °C", "Verlauf: Lufttemperatur ohne Nachkommastelle")
}

// R1: „Stand vor X Min“
do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    check(HomeRules.staleText(since: nil, now: now) == nil, "Stand: nie Daten → nil")
    check(HomeRules.staleText(since: now.addingTimeInterval(-20), now: now) == "Stand von gerade eben", "Stand: 20 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(5), now: now) == "Stand von gerade eben", "Stand: Zukunft wird geklemmt")
    check(HomeRules.staleText(since: now.addingTimeInterval(-60), now: now) == "Stand vor 1 Min", "Stand: 60 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(-185), now: now) == "Stand vor 3 Min", "Stand: 185 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(-3_600), now: now) == "Stand vor 1 Std", "Stand: 1 Std")
    check(HomeRules.staleText(since: now.addingTimeInterval(-5 * 3_600 - 59), now: now) == "Stand vor 5 Std", "Stand: 5 Std")
    check(HomeRules.staleText(since: now.addingTimeInterval(-86_400), now: now) == "Stand vor 1 Tag", "Stand: 1 Tag")
    check(HomeRules.staleText(since: now.addingTimeInterval(-3 * 86_400), now: now) == "Stand vor 3 Tagen", "Stand: 3 Tage")
}

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)

