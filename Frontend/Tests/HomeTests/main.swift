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
check(HomeRules.opensHistory(cardID: "ec_mS_cm") && HomeRules.opensHistory(cardID: "water_temp_C") && !HomeRules.opensHistory(cardID: "ph")
      && HomeRules.opensHistory(cardID: "air_temp_C") && HomeRules.opensHistory(cardID: "lux")
      && !HomeRules.opensHistory(cardID: "level_pct"), "Q4b: Tippen öffnet Verlauf nur bei Karten mit Kurve")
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
check(card(sum(ecLow), .ecMsCm)?.word == "viel zu wenig Dünger" && card(sum(ecLow), .ecMsCm)?.hint?.hasPrefix("Gib Dünger dazu.") == true, "EC zu niedrig")
var ecHigh = healthy(); ecHigh.alarms = [alarm("ec_mS_cm_high")]; ecHigh.measurements.ecMsCm = 3.5
check(card(sum(ecHigh), .ecMsCm)?.word == "viel zu viel Dünger", "EC zu hoch")
let fixtureAlarm = load(DeviceState.self, "rest/state.json")   // water_temp_C_high, 26,4 °C
let hot = sum(fixtureAlarm)
check(card(hot, .waterTempC)?.word == "zu warm" && card(hot, .waterTempC)?.level == .notice, "Wasser zu warm (Fixture)")
check(hot.level == .notice && hot.headline == "Wassertemperatur: zu warm", "Überschrift zu warm: \(hot.headline)")
var cold = healthy(); cold.measurements.waterTempC = 5
check(card(sum(cold), .waterTempC)?.word == "viel zu kalt", "Wassertemperatur unter Grenzwert ohne Alarm")
var dark = healthy(); dark.measurements.lux = 10
check(card(sum(dark), .lux)?.word == "gerade dunkel" && card(sum(dark), .lux)?.level == .good, "Licht 10 lx ohne Alarm: gerade dunkel, kein Problem")
check(card(ok, .lux)?.word == "Licht an", "Licht 12000 lx: Licht an")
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
check(general("dosing_limit_reached").headline == "Genug Dünger gegeben" && general("dosing_limit_reached").level == .settling && general("dosing_limit_reached").mood == .good, "dosing_limit_reached")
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
// Start: „Stand unbekannt“ steht nicht unter einer Überschrift, die das schon sagt (C63, Fund 21).
for data in DataStatus.allCases where data != .current {
    check(HomeRules.stageBadge(sum(healthy(), data: data), data: data) == nil && HomeRules.stageBadge(sum(water, data: data), data: data) == nil, "\(data): keine Zeile unter der Überschrift")
}
check(HomeRules.stageBadge(sum(healthy()), data: .current) == nil, "gut: keine Zeile")
check(HomeRules.stageBadge(multiSum, data: .current) == "Jetzt handeln", "Warnung: Zeile bleibt")
check(HomeRules.stageBadge(multiSum, data: .offline) == "Jetzt handeln", "Warnstufe bleibt auch bei altem Stand")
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
// Dashboard-Kachel: gleicher pH-Bereich wie auf Start (C55, F4), andere Größen behalten ihren Grenzwert.
check(PhRules.limits(.ph, phGuard: guardBand, threshold: nil) == Threshold(min: 5, max: 7), "Kachel: pH nutzt die Sperrgrenze")
check(PhRules.limits(.ph, phGuard: nil, threshold: Threshold(min: 5.5, max: 6.5)) == Threshold(min: 5.5, max: 6.5), "Kachel: ohne Sperrgrenze der Grenzwert")
check(PhRules.limits(.ecMsCm, phGuard: guardBand, threshold: Threshold(min: 1, max: 2)) == Threshold(min: 1, max: 2), "Kachel: andere Größen unverändert")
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
check(PhRules.isInstalled(.ok) && PhRules.isInstalled(.stale) && !PhRules.isInstalled(.notInstalled) && !PhRules.isInstalled(nil) && !PhRules.isInstalled(.unknown), "pH-Sensor vorhanden?")
check(SimpleHistoryRules.metrics(sensors: nil) == [.ecMsCm, .waterTempC], "Verlauf: ohne Sensorangaben nur die zwei festen Kurven")
var onlyPh = MetricMap<SensorStatus>(); onlyPh[.ph] = .ok
check(SimpleHistoryRules.metrics(sensors: onlyPh) == [.ecMsCm, .waterTempC], "Verlauf: pH auch mit Sensor nur im Entwicklermodus")
let phTh = PhRules.limits(.ph, phGuard: guardBand, threshold: thresholds[.ph])
check(phTh?.min == 5.0 && phTh?.max == 7.0, "pH-Bereich aus ph_guard")

check(HomeRules.goodHeadline == "Deinen Kräutern geht es gut", "Hauptaussage spricht von Kräutern")

// M2: Klima und Licht sichtbar (nur mit gemeldetem Sensor)
do {
    let ok = healthy()
    check(card(sum(ok), .airTempC)?.title == "Luft" && card(sum(ok), .airTempC)?.word == "angenehm", "Luft: Karte mit Sensor, angenehm")
    check(card(sum(ok), .airTempC)?.valueText?.contains("°C") == true && card(sum(ok), .airTempC)?.valueText?.contains("%") == false, "Luft: nur die Temperatur als Zahl")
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
    check(SimpleHistoryRules.metrics(sensors: all) == [.ecMsCm, .waterTempC, .airTempC, .airHumidityPct, .lux], "Verlauf: alle Diagramme mit allen Sensoren, ohne pH")
    var climateOnly = MetricMap<SensorStatus>(); climateOnly[.airTempC] = .ok; climateOnly[.airHumidityPct] = .ok; climateOnly[.lux] = .notInstalled
    check(SimpleHistoryRules.metrics(sensors: climateOnly) == [.ecMsCm, .waterTempC, .airTempC, .airHumidityPct], "Verlauf: Licht nicht verbaut, keine Lichtkurve")
    for m in SimpleHistoryRules.metrics(sensors: all) {
        let cardID = m == .airHumidityPct ? Metric.airTempC.rawValue : m.rawValue   // die Karte „Luft“ trägt die ID der Lufttemperatur
        check(HomeRules.opensHistory(cardID: cardID), "Karte \(cardID) öffnet den Verlauf (\(m.rawValue) hat eine Kurve)")
    }
    check(!HomeRules.opensHistory(cardID: Metric.levelPct.rawValue), "Wasser hat keine Kurve")
}

// C06: ehrliche Anzeigen
do {
    var paused = healthy(); paused.actuators.circulation.on = false; paused.actuators.circulation.mode = .off; paused.actuators.circulation.reason = .manual
    check(sum(paused).level != .good && sum(paused).headline.contains("Pumpe"), "Pumpe aus: Start nicht grün: \(sum(paused).headline)")
    var broken = healthy(); broken.sensorStatus[.levelPct] = .error; broken.measurements.levelPct = nil
    check(sum(broken).headline == "Wasser: keine Messung" && sum(broken).level != .good, "Füllstand error: \(sum(broken).headline)")
    var old = healthy(); old.sensorStatus[.levelPct] = .stale
    check(card(sum(old), .levelPct)?.word == "nicht aktuell" && sum(old).level != .good, "Füllstand stale: \(card(sum(old), .levelPct)?.word ?? "-")")
    var dryRun = healthy(); dryRun.actuators.circulation.on = false; dryRun.actuators.circulation.reason = .dryRunProtection
    check(sum(dryRun).headline == "Bitte Wasser nachfüllen" && sum(dryRun).level == .action, "Trockenlaufschutz: \(sum(dryRun).headline)")
    var unclearTank = dryRun; unclearTank.sensorStatus[.levelPct] = .error; unclearTank.measurements.levelPct = nil
    check(sum(unclearTank).headline == "Wasserstand unklar: Die Pumpe ist aus", "Füllstand unklar: nicht „nachfüllen“ (\(sum(unclearTank).headline))")
    var both = broken; both.actuators.circulation.on = false; both.actuators.circulation.reason = .dryRunProtection
    check(sum(both).headline == "Wasserstand unklar: Die Pumpe ist aus" && sum(both).level == .action && sum(both).items.count == 1, "Füllstand unklar, Pumpe aus: \(sum(both).headline) \(sum(both).items.count)")
    var blocked = healthy(); blocked.autoDosing = AutoDosingState(state: .blocked, reason: .dailyLimit, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 5)
    check(sum(blocked).level == .settling && sum(blocked).mood == .good && sum(blocked).headline == "Genug Dünger für heute", "Düngen gesperrt: \(sum(blocked).headline)")
    let incomplete = AutoDosingSettings(enabled: true)
    let setup = HomeRules.summary(state: healthy(), thresholds: thresholds, data: .current, dosing: incomplete)
    check(setup.level != .good && setup.headline.contains("nicht eingerichtet"), "Automatik ohne Werte: Start nicht grün: \(setup.headline)")
    var failsafe = healthy(); failsafe.alarms = [alarm("failsafe_active", .critical)]
    check(!(sum(failsafe).headline + (sum(failsafe).hint ?? "")).contains("abgeschaltet"), "Sicherheitsmodus auf Start: \(sum(failsafe).headline)")
}

// C63: „Jetzt handeln“ nie ohne Knopf
do {
    func red(_ what: String, _ code: String?, _ change: (inout DeviceState) -> Void) {
        var s = healthy(); change(&s)
        let result = sum(s)
        check(result.level == .action && result.action != nil, "\(what): rot mit Knopf (\(result.level), \(String(describing: result.action)))")
        if let code { check(result.action == .alarmHelp(code), "\(what): Hilfe zu \(code), nicht \(String(describing: result.action))") }
        check(sum(s, data: .offline).action == nil, "\(what): ohne Verbindung kein Knopf")
    }
    red("Tank leer", "level_empty") { $0.measurements.levelPct = 0; $0.alarms = [alarm("level_empty", .critical)] }
    red("Trockenlaufschutz", "level_empty") { $0.actuators.circulation.on = false; $0.actuators.circulation.reason = .dryRunProtection }
    red("Wasserstand unklar", "sensor_error:level_pct") {
        $0.sensorStatus[.levelPct] = .error; $0.measurements.levelPct = nil
        $0.actuators.circulation.on = false; $0.actuators.circulation.reason = .dryRunProtection
    }
    red("Wasser kritisch warm", "water_temp_c_high") { $0.alarms = [alarm("water_temp_c_high", .critical)] }
    red("Luft kritisch feucht", "air_humidity_pct_high") { $0.sensorStatus[.airTempC] = .ok; $0.sensorStatus[.airHumidityPct] = .ok
        $0.measurements.airTempC = 22; $0.measurements.airHumidityPct = 60; $0.alarms = [alarm("air_humidity_pct_high", .critical)] }
    red("unbekannte Warnung", "neu") { $0.alarms = [alarm("neu", .critical)] }
    red("Säuregrad sperrt Düngen", nil) { $0.autoDosing = AutoDosingState(state: .blocked, reason: .phOutOfRange, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 0) }
}

// R1: „Stand vor X Minuten“
do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    check(HomeRules.staleText(since: nil, now: now) == nil, "Stand: nie Daten → nil")
    check(HomeRules.staleText(since: now.addingTimeInterval(-20), now: now) == "Stand von gerade eben", "Stand: 20 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(5), now: now) == "Stand von gerade eben", "Stand: Zukunft wird geklemmt")
    check(HomeRules.staleText(since: now.addingTimeInterval(-60), now: now) == "Stand vor 1 Minute", "Stand: 60 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(-185), now: now) == "Stand vor 3 Minuten", "Stand: 185 s")
    check(HomeRules.staleText(since: now.addingTimeInterval(-3_600), now: now) == "Stand vor 1 Stunde", "Stand: 1 Std")
    check(HomeRules.staleText(since: now.addingTimeInterval(-5 * 3_600 - 59), now: now) == "Stand vor 5 Stunden", "Stand: 5 Std")
    check(HomeRules.staleText(since: now.addingTimeInterval(-86_400), now: now) == "Stand vor 1 Tag", "Stand: 1 Tag")
    check(HomeRules.staleText(since: now.addingTimeInterval(-3 * 86_400), now: now) == "Stand vor 3 Tagen", "Stand: 3 Tage")
}

// C49: Stufe „Regelt sich selbst“, Knopf auf der Bühne, Werte-Übersicht
do {
    check([HomeLevel.action, .good, .notice, .settling, .unknown].sorted() == [.good, .settling, .unknown, .notice, .action], "Rangfolge der Stufen")
    check(HomeRules.shown(.settling, data: .offline) == .unknown, "ohne Verbindung wird „regelt sich“ zu unbekannt")
    var mixed = healthy(); mixed.alarms = [alarm("dosing_limit_reached"), alarm("ec_mS_cm_low")]; mixed.measurements.ecMsCm = 0.5
    check(sum(mixed).level > .settling && sum(mixed).headline != "Genug Dünger gegeben", "echter Hinweis steht vor „regelt sich“: \(sum(mixed).headline)")
    for reason in [AutoDosingBlockReason.wifiLost, .rateLimit, .dailyLimit, .notCalibrated, .pumpOff, .unknown] {
        var s = healthy(); s.autoDosing = AutoDosingState(state: .blocked, reason: reason, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 0)
        check(sum(s).level == ([.wifiLost, .rateLimit, .dailyLimit].contains(reason) ? .settling : .notice), "Stufe bei \(reason)")
        check(sum(s).isSetup == (reason == .notCalibrated) && (sum(s).action == .blockHelp(.notCalibrated)) == (reason == .notCalibrated), "Einmessen ist Einrichtung mit Hilfe-Knopf: \(reason)")
        check(reason == .dailyLimit || !AutoDosingRules.shortTitle(reason).contains("heute"), "„für heute“ nur bei der Tagesgrenze: \(reason)")
    }
    var paused = healthy(); paused.actuators.circulation.mode = .off; paused.actuators.circulation.on = false; paused.actuators.circulation.reason = .manual
    check(sum(paused).action == .resumePump && sum(paused).mood == .notice, "Pause: Knopf „Weiter gießen“")
    check(sum(paused, data: .offline).action == nil, "ohne Verbindung kein Knopf, der nichts erreicht")
    check(card(sum(healthy(), data: .offline), .levelPct)?.statement == "Der Tank war zuletzt gut gefüllt.", "ohne Verbindung keine Aussage über jetzt")

    var noLevel = healthy(); noLevel.sensorStatus[.levelPct] = .error
    check(card(sum(noLevel), .levelPct)?.hint?.contains("läuft trotzdem") == false, "Füllstand gestört: nicht „läuft trotzdem weiter“")

    let calm = sum(healthy())
    check(HomeRules.attention(calm.cards).isEmpty && HomeRules.attention(sum(healthy(), data: .offline).cards).isEmpty, "Übersicht: nichts Auffälliges, auch nicht nur wegen fehlender Verbindung")
    var two = healthy(); two.measurements.waterTempC = 30; two.alarms = [alarm("water_temp_C_high")]; two.measurements.levelPct = 0; two.alarms.append(alarm("level_empty", .critical))
    check(HomeRules.attention(sum(two).cards).map(\.id) == ["level_pct", "water_temp_C"], "Auffälliges zuerst: \(HomeRules.attention(sum(two).cards).map(\.id))")

    // C61: Ringe in der Karte auf der Bühne
    func peek(_ s: DeviceState, data: DataStatus = .current, th: MetricMap<Threshold>? = thresholds, limit: Int = 4) -> [PeekValue] {
        HomeRules.peek(sum(s, data: data, th: th).cards, limit: limit) { HomeRules.gauge(for: $0, state: s, thresholds: th, phGuard: nil) }
    }
    let rings = peek(healthy())
    check(rings.map(\.id).prefix(3) == ["level_pct", "ec_mS_cm", "water_temp_C"] && rings.map(\.text).prefix(3) == ["genug", "gut", "21 °C"], "Ringe: \(rings.map(\.text))")
    check(rings.count <= 4 && peek(healthy(), limit: 2).map(\.id) == ["level_pct", "ec_mS_cm"], "Ringe: höchstens vier, bei größter Schrift zwei")
    check(peek(two).map(\.text).prefix(3) == ["leer", "zu warm", "gut"], "Ringe: Auffälliges zuerst: \(peek(two).map(\.text))")
    check(peek(two, limit: 2).allSatisfy { $0.level > .unknown }, "Ringe: auch bei größter Schrift Auffälliges zuerst")
    var few = healthy(); for m in [Metric.levelPct, .airTempC, .airHumidityPct, .lux] { few.sensorStatus[m] = .notInstalled }
    check(peek(few).map(\.id) == ["ec_mS_cm", "water_temp_C"], "Ringe: fehlender Sensor fehlt: \(peek(few).map(\.id))")
    var climate = healthy(); climate.measurements.airTempC = 22; climate.measurements.airHumidityPct = 50
    climate.sensorStatus[.airTempC] = .ok; climate.sensorStatus[.airHumidityPct] = .ok
    check(peek(climate).last?.id == "air_temp_C" && peek(climate).last?.text == "22 °C", "Ringe: vierter ist Luft: \(peek(climate).map(\.text))")
    for m in [Metric.airTempC, .airHumidityPct] { climate.sensorStatus[m] = .notInstalled }
    check(peek(climate).last?.id == "lux", "Ringe: ohne Klimasensor ist der vierte Licht")
    // Füllung nur aus dem, was das Gerät belegt
    check(rings[0].fill == 1 && rings[0].bandLo == nil && peek(two)[0].fill == 0, "Ring Wasser: voll oder leer, kein Zwischenstand")
    for level in [1.0, 40, 78, 100] { var s = healthy(); s.measurements.levelPct = level; check([0, 1].contains(peek(s).first { $0.id == "level_pct" }?.fill), "Ring Wasser bei \(level) %") }
    check(rings[2].fill == 0.5 && rings[2].bandLo == 0.25 && rings[2].bandHi == 0.75, "Ring Wassertemperatur: 21 °C mitten im guten Bereich")
    check(peek(healthy(), th: nil).dropFirst().allSatisfy { $0.fill == nil && $0.bandLo == nil }, "Ringe ohne Grenzen: nur die Spur")
    check(peek(noLevel).first?.text == "unklar" && peek(noLevel).first?.fill == nil, "Ring ohne Messung: „unklar“ und leer")
    let past = peek(healthy(), data: .offline)
    check(past.allSatisfy { $0.level == .unknown && !$0.text.contains("zuletzt") } && past.first?.fill == 1, "Ringe: alter Stand nie grün, kurz")
    check((peek(two) + past + peek(noLevel)).allSatisfy { $0.text.count <= 14 }, "Ringe: Texte bleiben kurz")
    check(rings.map(\.title).contains("Wassertemperatur"), "Ringe: voller Name für VoiceOver")

    // C61: Satz unter „Werte“
    func line(_ s: DeviceState, _ data: DataStatus = .current) -> CareLine { HomeRules.valuesLine(sum(s, data: data).cards, data: data) }
    check(line(healthy()).level == .good && line(healthy()).word == "Alle Werte gut", "Werte: alles gut")
    check(DataStatus.allCases.filter { $0 != .current }.allSatisfy { line(healthy(), $0).level == .unknown }, "Werte: alter Stand nie grün")
    check(line(two).level == .action && line(two).word == "2 Werte", "Werte: zählt Auffälliges: \(line(two).word)")
    check(line(noLevel).level == .notice && line(noLevel).word == "Ein Wert", "Werte: ein Sensor ohne Messung")
    check(HomeRules.valuesLine([], data: .current).level == .unknown, "Werte: ohne Karten kein Urteil")

    // C61: ohne aktiven Zeitplan ist Start nicht „gut“
    func planned(_ s: DeviceState, _ list: [CirculationSchedule]?, _ data: DataStatus = .current) -> HomeSummary {
        HomeRules.summary(state: s, thresholds: thresholds, data: data, schedules: list)
    }
    var auto = healthy(); auto.actuators.circulation.mode = .auto; auto.actuators.circulation.on = false; auto.actuators.circulation.reason = .schedule
    var off = settings.schedules.circulation; for i in off.indices { off[i].enabled = false }
    for list in [[], off] {
        let s = planned(auto, list)
        check(s.level == .notice && s.headline == "Kein Zeitplan aktiv" && s.action == .choosePlan && !s.isSetup, "ohne Zeitplan: \(s.headline)")
        check(CareRules.planLine(circulation: auto.actuators.circulation, schedules: list, data: .current).level == s.level, "Start und Pflege gleich")
    }
    var on = off; if on.isEmpty { check(false, "Fixture ohne Zeitplan") } else { on[0].enabled = true }
    check(planned(auto, on).level == .good && planned(auto, nil).level == .good, "mit Zeitplan oder nicht geladen: kein Hinweis")
    var halted = auto; halted.actuators.circulation.mode = .off; halted.actuators.circulation.reason = .manual
    check(planned(halted, []).action == .resumePump && planned(halted, []).items.count == 1, "pausiert: nur ein Punkt")
    check(planned(auto, [], .offline).action == nil, "ohne Verbindung kein Knopf")

    func bar(_ s: DeviceState, _ m: Metric, _ th: MetricMap<Threshold>? = thresholds) -> RangeGauge? {
        sum(s).cards.first { $0.id == m.rawValue }.flatMap { HomeRules.gauge(for: $0, state: s, thresholds: th, phGuard: nil) }
    }
    check(bar(healthy(), .waterTempC)?.position == 0.5 && bar(healthy(), .waterTempC)?.contains == true, "Balken: 21 °C liegt mitten in 16 bis 26 °C")
    check(bar(healthy(), .levelPct) == nil && bar(healthy(), .lux) == nil && bar(healthy(), .waterTempC, nil) == nil, "Balken nur mit beiden Grenzen vom Gerät")
    check(bar(two, .waterTempC)?.contains == false && bar(two, .waterTempC)?.position ?? 0 <= 1, "Balken: zu warm liegt außerhalb")
    var humid = healthy(); humid.measurements.airHumidityPct = 95; humid.alarms = [alarm("air_humidity_pct_high")]
    check(bar(humid, .airTempC) == nil, "Luft zu feucht: kein grüner Temperatur-Balken")
    check(RangeGauge(value: 5, threshold: Threshold(min: 5, max: 5)) == nil && RangeGauge(value: 5, threshold: Threshold(min: 1, max: nil)) == nil, "Balken: unbrauchbare Grenzen")
}

// C58: Ampel (Entscheidung Noah 2026-12-23). Gelb = außerhalb, Rot = mehr als die halbe Breite außerhalb oder über dem Messbereich.
do {
    typealias Side = ValueRules.Side
    func light(_ v: Double, _ m: Metric, _ lo: Double?, _ hi: Double?, out: Bool = false) -> HomeLevel {
        ValueRules.verdict(v, for: m, threshold: Threshold(min: lo, max: hi), outOfRange: out).level
    }
    let water: [(Double, HomeLevel)] = [(16, .good), (26, .good), (15.9, .notice), (26.1, .notice), (11, .notice), (31, .notice), (10.9, .action), (31.1, .action)]
    for (v, level) in water { check(light(v, .waterTempC, 16, 26) == level, "Ampel Wasser \(v): \(light(v, .waterTempC, 16, 26))") }
    let ec: [(Double, HomeLevel)] = [(1.0, .good), (1.8, .good), (0.7, .notice), (0.5, .action), (1.9, .notice), (1.99, .notice), (2.0, .action)]
    for (v, level) in ec { check(light(v, .ecMsCm, 1.0, 1.8) == level, "Ampel Nährstoffe \(v): \(light(v, .ecMsCm, 1.0, 1.8))") }
    check(light(100, .waterTempC, nil, 26) == .notice && light(-50, .waterTempC, 16, nil) == .notice, "Nur eine Grenze: höchstens gelb")
    check(light(5, .waterTempC, 16, nil, out: true) == .action, "Über dem Messbereich: rot")
    check(light(100_000, .lux, 1000, 2000, out: true) == .notice && light(0, .lux, 5000, 6000) == .notice, "Licht nie rot")
    check(light(21, .waterTempC, nil, nil) == .unknown && ValueRules.verdict(21, for: .waterTempC, threshold: nil).level == .unknown, "Ohne Grenzen kein Urteil")
    check(light(.nan, .waterTempC, 16, 26) == .unknown, "NaN: kein Urteil")
    check(light(30, .waterTempC, 20, 20) == .notice, "Bereich ohne Breite: höchstens gelb")

    // Worte
    func word(_ v: Double, _ m: Metric, _ lo: Double?, _ hi: Double?) -> String { ValueRules.word(for: m, ValueRules.verdict(v, for: m, threshold: Threshold(min: lo, max: hi))) }
    check(word(1.4, .ecMsCm, 1, 1.8) == "gut" && word(1.9, .ecMsCm, 1, 1.8) == "zu viel Dünger" && word(2, .ecMsCm, 1, 1.8) == "viel zu viel Dünger", "Worte Nährstoffe")
    check(word(10, .waterTempC, 16, 26) == "viel zu kalt" && word(20, .airHumidityPct, 30, 85) == "zu trocken" && word(50, .airHumidityPct, 30, 85) == "angenehm", "Worte Temperatur und Feuchte")
    // Wort statt Zahl mit Einheit
    for m in Metric.allCases {
        let text = ValueRules.reading(1.5, for: m, threshold: Threshold(min: 1, max: 1.8))
        check(m == .waterTempC || m == .airTempC ? text == "2 °C" : !text.contains(where: \.isNumber) && !text.contains("%"), "Ohne Einheit: \(m) \(text)")
    }
    check(ValueRules.reading(5, for: .lux, threshold: nil) == "dunkel" && ValueRules.reading(9000, for: .lux, threshold: nil) == "hell", "Licht ohne Grenzen nur beschrieben")

    // Start: dieselbe Ampel
    var hot = healthy(); hot.measurements.waterTempC = 60
    check(card(sum(hot), .waterTempC)?.level == .action && sum(hot).headline == "Wassertemperatur: viel zu warm" && sum(hot).level == .action, "Start rot: \(sum(hot).headline)")
    hot.sensorStatus[.waterTempC] = .stale
    check(card(sum(hot), .waterTempC)?.level == .notice && card(sum(hot), .waterTempC)?.word == "zu warm", "Alter Wert wird nicht rot")
    var over = healthy(); over.measurements.ecMsCm = 2.0; over.sensorStatus[.ecMsCm] = .outOfRange; over.alarms = [alarm("ec_mS_cm_high")]
    check(card(sum(over), .ecMsCm)?.word == "viel zu viel Dünger" && card(sum(over), .ecMsCm)?.level == .action, "EC über Messbereich: rot, auch wenn der Alarm nur warnt")
    check(card(sum(healthy()), .ecMsCm)?.valueText == nil && card(sum(healthy()), .lux)?.valueText == nil, "Start ohne mS/cm und lx")
    check(sum(hot, data: .offline).cards.allSatisfy { $0.level != .good }, "Ohne Verbindung nie grün")
}

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)

