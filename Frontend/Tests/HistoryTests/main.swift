import Foundation

// Test der Verlaufs-Aufbereitung (LTTB, Segmentierung an null-Lücken) ohne UI und ohne Test-Target.
// Aufruf: run-history-tests.sh

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() {
        failures += 1
        print("  FEHLER: \(message)")
    }
}

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func point(_ i: Int, _ v: Double, step: Double = 10) -> SeriesPoint {
    SeriesPoint(t: t0.addingTimeInterval(Double(i) * step), avg: v, min: v - 0.1, max: v + 0.1)
}

// 1. LTTB: Anzahl, Endpunkte, Reihenfolge, Spitzen
let sine = (0..<5000).map { point($0, sin(Double($0) / 80) * 10) }
var spiky = sine
spiky[2501] = point(2501, 50) // einzelner Ausreißer muss überleben
let reduced = LTTB.downsample(spiky, threshold: 200)
check(reduced.count == 200, "LTTB liefert genau threshold Punkte (\(reduced.count))")
check(reduced.first == spiky.first && reduced.last == spiky.last, "erster und letzter Punkt bleiben")
check(zip(reduced, reduced.dropFirst()).allSatisfy { $0.t < $1.t }, "Zeit streng aufsteigend")
check(reduced.contains { $0.avg == 50 }, "Ausreißer bleibt erhalten")
check(LTTB.downsample(sine, threshold: 6000) == sine, "weniger Punkte als Schwelle: unverändert")
check(LTTB.downsample(sine, threshold: 2) == sine, "Schwelle < 3: unverändert")

// 2. Segmentierung an null-Lücken
func hp(_ i: Int, _ v: Double?) -> HistoryPoint {
    let values: [Metric: Aggregate] = v.map { [.ecMsCm: Aggregate(avg: $0, min: $0, max: $0)] } ?? [:]
    return HistoryPoint(tUtc: t0.addingTimeInterval(Double(i) * 300), values: MetricMap(values))
}
let pts = [nil, 1, 1, nil, nil, 2, nil, 3, 3, 3, nil].enumerated().map { hp($0.offset, $0.element) }
let segs = SeriesBuilder.segments(from: pts, metric: .ecMsCm)
check(segs.map(\.points.count) == [2, 1, 3], "Segmente [2,1,3], war \(segs.map(\.points.count))")
check(segs.map(\.id) == [0, 1, 2], "Segment-IDs fortlaufend")
check(SeriesBuilder.segments(from: pts, metric: .lux).isEmpty, "Messgröße ohne Daten: keine Segmente")

// 3. Downsampling bewahrt Lücken
let big = [SeriesSegment(id: 0, points: (0..<3000).map { point($0, Double($0 % 50)) }),
           SeriesSegment(id: 1, points: (4000..<6000).map { point($0, Double($0 % 70)) }),
           SeriesSegment(id: 2, points: [point(7000, 1)])]
let down = SeriesBuilder.downsample(big, maxPoints: 1000)
let shown = down.reduce(0) { $0 + $1.points.count }
check(down.count == 3, "Segmentzahl bleibt")
check(shown <= 1010 && shown >= 900, "Gesamtbudget ca. 1000 (\(shown))")
check(down[0].points.last!.t < down[1].points.first!.t && down[1].points.first!.t >= point(4000, 0).t, "kein Punkt in der Lücke")
check(down[2].points.count == 1, "Einzelpunkt-Segment bleibt")
check(SeriesBuilder.downsample(big, maxPoints: 100_000) == big, "unter Budget: unverändert")

// 4. Gegen den Mock. Zeitpunkt so gewählt, dass beide absichtlichen Lücken im Fenster liegen:
//    tägliche EC-Lücke 03:00–03:25 UTC und Neustart-Lücke 12:00–12:20 UTC (alle Messgrößen, jeder 7. Tag).
//    Lücken, die kürzer als ein Bucket sind (7 d: 30 min, 30 d: 60 min), mittelt das Gerät weg: dort keine Lücke erwartet.
let now = Date(timeIntervalSince1970: 20_835 * 86_400 + 12.5 * 3_600)
let mock = MockDeviceClient(clock: { now }, latency: .zero, timeoutDelay: .zero, liveInterval: .seconds(1))
let expectedSegments: [HistoryRange: (water: Int, ec: Int)] = [.hour: (2, 2), .day: (2, 3)]
for range in HistoryRange.allCases {
    let response = try await mock.history(from: now.addingTimeInterval(-range.duration), to: now,
                                          resolution: range.resolution, fields: [.waterTempC, .ecMsCm])
    check(response.points.count <= 1000, "\(range.title): höchstens 1000 Punkte (\(response.points.count))")
    let built = SeriesBuilder.build(response: response, metrics: [.waterTempC, .ecMsCm], maxPoints: 1000)
    let water = built[.waterTempC]!, ec = built[.ecMsCm]!
    check(water.shownCount <= 1010 && ec.shownCount <= 1010, "\(range.title): ≤ 1010 Punkte nach Downsampling")
    if let expected = expectedSegments[range] {
        check(water.segments.count == expected.water, "\(range.title): Wasser-Segmente \(water.segments.count), erwartet \(expected.water)")
        check(ec.segments.count == expected.ec, "\(range.title): EC-Segmente \(ec.segments.count), erwartet \(expected.ec)")
    } else {
        check(!water.isEmpty && !ec.isEmpty, "\(range.title): Daten vorhanden")
    }
    for p in ec.allPoints {
        let s = p.t.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400)
        if range == .day { check(!(s >= 10_800 && s + 300 <= 12_300), "24 h: kein EC-Punkt mitten in der EC-Lücke (s=\(s))") }
    }
}

// 5. Laden: Zeitraum je Diagramm, ein Aussetzer nimmt gute Diagramme nicht weg.
let zone = TimeZone(identifier: "Europe/Berlin")!
func historyDevice() -> ScriptedDeviceClient { ScriptedDeviceClient(base: MockDeviceClient(latency: .zero, liveInterval: .seconds(1))) }
let deviceA = historyDevice(), deviceB = historyDevice()
var time = Date()
let model = HistoryModel(standardRange: .week, clock: { time })
func load(_ client: ScriptedDeviceClient = deviceA, device: Int = 1, force: Bool = false) async {
    await model.load(client: client, device: device, timeZone: zone, force: force)
}
/// Wartet auf eine Bedingung, höchstens zwei Sekunden: Ein Fehler soll den Test nicht hängen lassen.
func until(_ what: String, _ done: () -> Bool) async {
    for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    check(done(), "Zeitüberschreitung: \(what)")
}
deviceA.script[.history] = [.fail(.timeout)]
await load()
check(model.commonFailure != nil && model.charts.isEmpty && model.loading.isEmpty, "Ohne Daten: Fehler wird gezeigt")
await load()
check(deviceA.count(.history) == 1, "Gescheitertes wartet auf den nächsten Takt")
await model.retry(client: deviceA, device: 1, timeZone: zone)
let first = model.charts
check(first.count == 2 && model.commonFailure == nil && !model.refreshFailed, "„Erneut versuchen“ lädt sofort")
check(deviceA.historyRequests.last?.fields == [.waterTempC, .ecMsCm], "Gleicher Zeitraum: eine gemeinsame Anfrage")
check(first[.ecMsCm]?.bars.count == 7 && first[.waterTempC]?.bars.isEmpty == true, "Balken nur für Nährstoffe")
let loadedAt = model.loadedAt
for force in [true, false] {
    time += 61
    deviceA.script[.history] = [.fail(.timeout)]
    await load(force: force)
    check(model.charts == first && model.refreshFailed && model.commonFailure == nil, "Aussetzer (Ziehen: \(force)): Diagramme bleiben, Hinweis erscheint")
    check(model.loadedAt == loadedAt, "Stand bleibt der des letzten Erfolgs")
}
time += 61
await load()
check(!model.refreshFailed && model.loadedAt != loadedAt, "Wieder da: Hinweis weg")

// Ein Wechsel lädt nur dieses Diagramm.
var requests = deviceA.count(.history)
let waterBefore = model.charts[.waterTempC]
model.setRange(.day, for: .ecMsCm)
check(!model.isCurrent(.ecMsCm) && model.isCurrent(.waterTempC), "Nach dem Wechsel wartet nur ein Diagramm")
await load()
check(deviceA.count(.history) == requests + 1 && deviceA.historyRequests.last?.fields == [.ecMsCm], "Wechsel: eine Anfrage nur für Nährstoffe")
check(model.charts[.waterTempC] == waterBefore && model.charts[.ecMsCm]?.range == .day && model.charts[.ecMsCm]?.bars.count == 12, "Anderes Diagramm unberührt")
await load()
check(deviceA.count(.history) == requests + 1, "Frische Diagramme werden nicht noch einmal geladen")
model.setRange(.month, for: .waterTempC)
deviceA.script[.history] = [.fail(.timeout)]
await load()
check(model.failures[.waterTempC] != nil && model.failures[.ecMsCm] == nil && model.commonFailure == nil && !model.refreshFailed, "Fehler trifft nur die eigene Karte")
// Gerät wieder da: Fehler vergessen heißt sofort wieder fällig, ohne Fehler passiert nichts.
let kept = model.charts[.ecMsCm]
check(model.forgetFailures() && model.failures.isEmpty && model.charts[.ecMsCm] == kept, "Wieder verbunden: Fehler weg, Diagramme bleiben")
check(!model.forgetFailures(), "Ohne Fehler nichts zu tun")
for word in ["Zeitüberschreitung", "Verbindungsfehler", "HTTP"] { check(!SimpleHistoryRules.failureText.contains(word), "Verlauf: kein Fachwort \(word)") }
check(HistoryStatus.failed.level == .unknown, "Nicht geladen: grau, nicht rot")
model.setRange(.week, for: .waterTempC)
check(model.failures[.waterTempC] == nil && model.isCurrent(.waterTempC), "Zurück zum alten Zeitraum: Diagramm ist noch da")
await load()

// Veraltete Antwort: Der Zeitraum wechselt, während die Anfrage unterwegs ist.
model.setRange(.month, for: .ecMsCm)
deviceA.script[.history] = [.hold]
let stale = Task { await load() }
await until("Anfrage unterwegs") { deviceA.isHolding(.history) }
check(model.loading == [.ecMsCm], "Nur das eine Diagramm lädt")
model.setRange(.week, for: .ecMsCm)
deviceA.release(.history)
await stale.value
check(model.charts[.ecMsCm]?.range == .week && model.loading.isEmpty, "Antwort für den alten Zeitraum verworfen, neuer geladen")

// Nie zwei Anfragen gleichzeitig, auch bei verschiedenen Zeiträumen und zwei Aufrufern.
model.setRange(.day, for: .ecMsCm)
model.setRange(.month, for: .waterTempC)
requests = deviceA.count(.history)
deviceA.always[.history] = .delay(.milliseconds(20))
let one = Task { await load() }, two = Task { await load() }
await one.value
await two.value
deviceA.always[.history] = nil
check(deviceA.maxOpenHistory == 1, "Höchstens eine Anfrage gleichzeitig (\(deviceA.maxOpenHistory))")
check(deviceA.count(.history) == requests + 2, "Zwei Zeiträume, zwei Aufrufer: trotzdem nur zwei Anfragen (\(deviceA.count(.history) - requests))")

// Abbruch ist kein Gerätefehler und blockiert die Warteschlange nicht.
time += 61
deviceA.script[.history] = [.cancelled]
await load()
check(model.failures.isEmpty && model.loading.isEmpty, "Abbruch: kein Fehler, keine Ladeanzeige")
let aborted = Task { await load(force: true) }
aborted.cancel()
await aborted.value
await load(force: true)
check(model.failures.isEmpty && model.loading.isEmpty && model.charts.count == 2, "Nach einem Abbruch lädt der nächste Aufruf")

// Gerätewechsel: Diagramme von A verschwinden, eine hängende Anfrage an A hält B nicht auf, ihre späte Antwort zählt nicht.
time += 61
deviceA.script[.history] = [.hold]
let late = Task { await load() }
await until("Anfrage an A") { deviceA.isHolding(.history) }
deviceB.always[.history] = .fail(.timeout)
await load(deviceB, device: 2)
check(model.charts.isEmpty && model.commonFailure != nil, "Anderes Gerät: nichts vom alten")
deviceA.release(.history)
await late.value
check(model.charts.isEmpty && model.loading.isEmpty, "Späte Antwort vom alten Gerät: verworfen")
check(model.key(device: 1, timeZone: zone) != model.key(device: 2, timeZone: zone), "Gerätewechsel startet das Laden neu")

// Zeitraum merken: je Messgröße, Unbekanntes und „1 h“ fallen auf den Standard zurück.
let suite = "herbs-history-tests"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
func stored() -> HistoryModel { HistoryModel(standardRange: .week, defaults: defaults) }
check(stored().range(for: .ecMsCm) == .week, "Ab Werk 7 Tage")
stored().setRange(.month, for: .waterTempC)
check(stored().range(for: .waterTempC) == .month && stored().range(for: .ecMsCm) == .week, "Zeitraum übersteht den Neustart, je Messgröße")
defaults.set(["ec_mS_cm": "hour", "water_temp_C": "jahr", "neu": "day"], forKey: HistoryRangeStore.key)
check(stored().range(for: .ecMsCm) == .week && stored().range(for: .waterTempC) == .week, "Unbekannte Werte: Standard")
defaults.removePersistentDomain(forName: suite)
let shared = HistoryModel()
shared.sharedRange = .hour
check(Metric.allCases.allSatisfy { shared.range(for: $0) == .hour }, "Entwickler-Verlauf: ein Zeitraum für alle")

// Säuregrad: Diagramm nur im Entwicklermodus und nur mit Sensor.
var sensors = MetricMap<SensorStatus>()
sensors[.ph] = .notInstalled
check(!HistoryModel.selectable(sensors: nil).contains(.ph) && !HistoryModel.selectable(sensors: sensors).contains(.ph), "Entwickler: kein pH ohne Sensor")
sensors[.ph] = .ok
check(HistoryModel.selectable(sensors: sensors).contains(.ph) && !SimpleHistoryRules.metrics(sensors: sensors).contains(.ph), "pH mit Sensor: Entwickler ja, Standard nein")

// 6. Zustand der Karte: Ampel mit Wort, ohne frische Werte grau.
let limits = Threshold(min: 1, max: 1.8)
func status(_ value: Double, age: TimeInterval = 0, data: DataStatus = .current, sensor: SensorStatus? = .ok, for metric: Metric = .ecMsCm,
            _ threshold: Threshold? = limits) -> HistoryStatus {
    SimpleHistoryRules.status(for: metric, last: SeriesPoint(t: now.addingTimeInterval(-age), avg: value, min: value, max: value), threshold: threshold,
                              sensor: sensor, resolution: 300, data: data, now: now, timeZone: zone)
}
func sentence(_ status: HistoryStatus) -> String { status.word + status.rest }
check(status(1.4) == HistoryStatus(level: .good, word: "Gut", rest: " · so viel Dünger ist im Wasser") && status(1.4, age: 600).level == .good, "Gut, bis zwei Messabschnitte alt")
check(status(1.9).level == .notice && sentence(status(1.9)) == "Zu viel Dünger im Wasser", "Gelb: \(sentence(status(1.9)))")
check(status(0.5).level == .action && sentence(status(0.5)) == "Viel zu wenig Dünger im Wasser", "Rot: \(sentence(status(0.5)))")
check(status(1.9, sensor: .outOfRange).level == .action, "Über dem Messbereich: rot")
for old in [status(1.4, age: 601), status(9, age: 3 * 86_400), status(1.4, sensor: .stale)] {
    check(old.level == .unknown && old.isOld && old.word == "Alter Stand" && old.rest.hasSuffix(" Uhr"), "Alt: grau, \(sentence(old))")
}
// C63: Der letzte Punkt ist noch jung, der Sensor aber schon ausgefallen.
for broken in [SensorStatus.error, .missing] {
    check(status(1.4, sensor: broken) == HistoryStatus(level: .unknown, word: "Keine Messung", rest: " · prüfe den Sensor", isOld: true), "Sensor \(broken): grau, kein Urteil")
    check(status(1.4, data: .offline, sensor: broken).word == "Alter Stand", "ohne Verbindung zählt das Alter")
}
for data in DataStatus.allCases {
    check((status(1.4, data: data).level == .good) == (data == .current) && status(1.4, data: data).isOld == (data != .current), "Verlauf \(data): nur mit frischen Daten grün")
}
check(status(1.4, nil).level == .unknown && status(1.4, nil).word == "Gemessen" && !status(1.4, nil).isOld, "Ohne Grenzen: grau, aber nicht alt")
let warm = Threshold(min: 16, max: 26)
check(sentence(status(21, for: .waterTempC, warm)) == "Angenehm · das Wasser hat 21 °C" && sentence(status(32, for: .waterTempC, warm)) == "Viel zu warm · das Wasser hat 32 °C"
      && sentence(status(22, for: .airTempC, warm)) == "Angenehm · die Luft hat 22 °C", "Temperatur steht im Satz")
check(sentence(status(90, for: .airHumidityPct, Threshold(min: 30, max: 85))) == "Zu feucht für die Kräuter"
      && sentence(status(50, for: .lux, Threshold(min: 200, max: nil))) == "Zu dunkel für die Kräuter", "Feuchte und Licht außerhalb")
let day = status(5000, for: .lux, nil), night = status(3, for: .lux, nil)
check(day.word == "Hell" && night.word == "Dunkel" && day.level == .unknown && day.symbol != nil && day.symbol != night.symbol, "Licht ohne Grenzen: beschreiben, kein Urteil")
for metric in SimpleHistoryRules.metrics + [.airTempC, .airHumidityPct, .lux] {
    let text = sentence(status(1.4, for: metric))
    check(!["mS", "%", "lx"].contains(where: text.contains) && !text.hasSuffix(" · "), "Keine Einheit außer °C: \(text)")
}
let berlin = TimeZone(identifier: "Europe/Berlin")!
func when(_ hoursAgo: Double) -> String { SimpleHistoryRules.timeText(now.addingTimeInterval(-hoursAgo * 3600), now: now, timeZone: berlin) }
check(when(1).hasPrefix("heute, ") && when(1).hasSuffix(" Uhr"), "heute: \(when(1))")
check(when(24).hasPrefix("gestern, "), "gestern: \(when(24))")
check(!when(72).hasPrefix("heute") && !when(72).hasPrefix("gestern") && when(72).contains("."), "älter: mit Datum (\(when(72)))")

// 7. Antippen im Diagramm: Einzelpunkt treffen, in der Lücke nichts.
func point(_ offset: TimeInterval) -> SeriesPoint { SeriesPoint(t: now.addingTimeInterval(offset), avg: 1, min: 1, max: 1) }
let gapped = MetricSeries(segments: [SeriesSegment(id: 0, points: [point(0), point(300)]), SeriesSegment(id: 1, points: [point(3000)])],
                          rawCount: 3, shownCount: 3)
check(gapped.point(at: now.addingTimeInterval(200), resolution: 300) == point(300), "Nächster Punkt")
check(gapped.point(at: now.addingTimeInterval(1500), resolution: 300) == nil, "Lücke: kein Punkt")
check(gapped.point(at: now.addingTimeInterval(3100), resolution: 300) == point(3000), "Einzelpunkt ist erreichbar")

// 8. C44: Kernaussage, die VoiceOver zum Diagramm vorliest.
func speech(_ series: MetricSeries, _ lower: Double?, _ upper: Double?) -> String {
    ChartSpeech.core(series, lower: lower, upper: upper) { String(Int($0)) }
}
func valued(_ values: [Double]) -> [SeriesPoint] { values.enumerated().map { SeriesPoint(t: now.addingTimeInterval(Double($0.offset) * 300), avg: $0.element, min: $0.element, max: $0.element) } }
func line(_ parts: [[Double]]) -> MetricSeries {
    MetricSeries(segments: parts.enumerated().map { SeriesSegment(id: $0.offset, points: valued($0.element)) },
                 rawCount: parts.joined().count, shownCount: parts.joined().count)
}
check(speech(line([]), 1, 9) == "Keine Daten", "Ohne Werte")
check(speech(line([[4, 6]]), nil, nil) == "Zwischen 4 und 6.", "Ohne Grenzen nur die Spanne")
check(speech(line([[5, 5]]), 1, 9) == "Durchgehend 5. Immer innerhalb der Grenzen.", "Ein Wert, innerhalb")
check(speech(line([[0, 6]]), 1, 9) == "Zwischen 0 und 6. Zeitweise unter der unteren Grenze.", "Darunter")
check(speech(line([[4, 12]]), 1, 9) == "Zwischen 4 und 12. Zeitweise über der oberen Grenze.", "Darüber")
check(speech(line([[0], [12]]), 1, 9) == "Zwischen 0 und 12. Zeitweise unter der unteren und über der oberen Grenze. Eine Lücke ohne Daten.", "Beides mit Lücke")
check(speech(line([[4], [5], [6]]), nil, 9).hasSuffix("Immer innerhalb der Grenzen. 2 Lücken ohne Daten."), "Mehrere Lücken")

check(ChartSpeech.core(line([[4], [12]]), lower: 1, upper: 9, format: nil) == "Zeitweise über der oberen Grenze. Eine Lücke ohne Daten.", "Ohne Zahlen im Standardmodus")

// 9. C58: Balken nach der Uhr des Geräts.
var berlinCalendar = Calendar(identifier: .gregorian)
berlinCalendar.timeZone = berlin
func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date { berlinCalendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))! }
func spans(_ range: HistoryRange, _ now: Date) -> [DateInterval] { HistoryBars.intervals(range: range, now: now, timeZone: berlin) }
/// Messpunkte mit festem Wert, lückenlos in `[from, to)`.
func steady(_ from: Date, _ to: Date, _ step: Double, _ value: Double) -> [SeriesPoint] {
    stride(from: from.timeIntervalSince1970, to: to.timeIntervalSince1970, by: step).map { SeriesPoint(t: Date(timeIntervalSince1970: $0), avg: value, min: value, max: value) }
}
let noon = at(2026, 12, 23, 13, 30)
for (range, count) in [(HistoryRange.day, 12), (.week, 7), (.month, 30)] {
    // Normaltag und beide Zeitumstellungen (29.03. und 25.10.2026), jeweils zu jeder halben Stunde.
    for start in [at(2026, 12, 23, 0), at(2026, 3, 29, 0), at(2026, 3, 30, 0), at(2026, 10, 25, 0), at(2026, 10, 26, 0)] {
        for half in 0..<48 {
            let now = start.addingTimeInterval(Double(half) * 1800 + 60)
            let all = spans(range, now)
            check(all.count == count && all.last!.start <= now && all.last!.end > now, "\(range) \(now): \(all.count) Balken bis jetzt")
            check(zip(all, all.dropFirst()).allSatisfy { $0.end == $1.start }, "\(range) \(now): lückenlos")
            check(all.allSatisfy { berlinCalendar.component(.minute, from: $0.start) == 0 && (range == .day || berlinCalendar.component(.hour, from: $0.start) == 0) },
                  "\(range) \(now): Beginn zur vollen Stunde, Tage um Mitternacht")
        }
    }
}
check(spans(.hour, noon).isEmpty, "1 h hat keine Balken")
check(spans(.week, at(2026, 3, 30, 12)).map(\.duration)[5] == 23 * 3600 && spans(.week, at(2026, 10, 26, 12)).map(\.duration)[5] == 25 * 3600, "Tage der Zeitumstellung haben 23 und 25 Stunden")

// Zeitmarken der Kurven: höchstens drei, im Fenster, in Reihenfolge, auch kurz nach Mitternacht und bei der Zeitumstellung.
for range in SimpleHistoryRules.ranges {
    for now in [noon, at(2026, 12, 23, 0, 1), at(2026, 12, 23, 23, 59), at(2026, 3, 29, 12), at(2026, 10, 25, 23, 50)] {
        let marks = HistoryBars.timeMarks(range: range, now: now, timeZone: berlin)
        check(marks.count == 3 && zip(marks, marks.dropFirst()).allSatisfy { $0.date < $1.date }, "\(range) \(now): drei Marken")
        check(marks.allSatisfy { $0.date >= now.addingTimeInterval(-range.duration) && $0.date <= now }, "\(range) \(now): Marken im Fenster")
    }
}
check(HistoryBars.timeMarks(range: .week, now: noon, timeZone: berlin).last?.text == "heute", "Woche endet mit „heute“")

// Durchschnitt, Lücke, angebrochen
let days = spans(.week, noon)
var samples = steady(days[0].start, days[0].end, 1800, 1.2) + steady(days[1].start, days[1].start.addingTimeInterval(43_200), 1800, 1.0)
samples += steady(days[1].start.addingTimeInterval(43_200), days[1].end, 1800, 2.0) + steady(days[3].start, days[3].start.addingTimeInterval(11 * 3600), 1800, 1.5)
samples += steady(days[4].start, days[4].start.addingTimeInterval(12 * 3600), 1800, 1.5) + steady(days[6].start, noon, 1800, 1.4)
let bars = HistoryBars.build(points: samples, range: .week, resolution: 1800, now: noon, timeZone: berlin)
check(abs(bars[0].average! - 1.2) < 1e-9 && abs(bars[1].average! - 1.5) < 1e-9, "Durchschnitt je Tag, Mitternacht gehört zum neuen Tag")
check(bars[2].average == nil && !bars[2].isPartial && bars[5].average == nil, "Lücke bleibt leer")
check(bars.map(\.isPartial) == [false, false, false, true, false, false, true], "Unter der Hälfte und heute: angebrochen (\(bars.map(\.isPartial)))")
check(HistoryBars.build(points: [], range: .day, resolution: 300, now: noon, timeZone: berlin).allSatisfy { $0.average == nil }, "Ganz ohne Messung: 12 leere Plätze")
let long = spans(.week, at(2026, 10, 26, 12))[5]
let longBar = HistoryBars.build(points: steady(long.start, long.end, 1800, 1.3), range: .week, resolution: 1800, now: at(2026, 10, 26, 12), timeZone: berlin)[5]
check(!longBar.isPartial && abs(longBar.average! - 1.3) < 1e-9, "25-Stunden-Tag ist vollständig")

// Beschriftung und Sprache
check(HistoryBars.label(bars[6], range: .week, now: noon, timeZone: berlin) == "heute" && HistoryBars.label(bars[5], range: .week, now: noon, timeZone: berlin).hasPrefix("Di"), "Wochentage")
let blocks = HistoryBars.build(points: [], range: .day, resolution: 300, now: noon, timeZone: berlin)
check(HistoryBars.label(blocks[11], range: .day, now: noon, timeZone: berlin) == "12 Uhr" && HistoryBars.spanText(blocks[5], range: .day, timeZone: berlin).hasSuffix("0 bis 2 Uhr")
      && HistoryBars.spanText(blocks[4], range: .day, timeZone: berlin).hasSuffix("22 bis 24 Uhr"), "Uhrzeiten: \(HistoryBars.spanText(blocks[4], range: .day, timeZone: berlin))")
check(HistoryBars.speech(bars, range: .week, threshold: limits) == "7 Balken, je ein Tag: 5-mal gut, 2-mal nichts aufgezeichnet.", HistoryBars.speech(bars, range: .week, threshold: limits))
check(HistoryBars.top(bars, threshold: limits) > 1.8 && HistoryBars.top([], threshold: nil) > 0, "Skala reicht über den guten Bereich")

// Anfrage reicht bis zum Beginn des ersten Balkens, auch am Abend eines 25-Stunden-Tags.
for (range, now) in [(HistoryRange.day, at(2026, 10, 25, 13, 59)), (.week, at(2026, 10, 25, 23, 50)), (.month, at(2026, 11, 10, 23, 50)), (.week, noon)] {
    let client = ScriptedDeviceClient(base: MockDeviceClient(clock: { now }, latency: .zero, liveInterval: .seconds(1)))
    let model = HistoryModel(standardRange: range, clock: { now })
    await model.load(client: client, device: 1, timeZone: berlin)
    let chart = model.charts[.ecMsCm]!
    check(client.historyRequests[0].from <= chart.bars[0].start, "\(range): erster Balken vollständig angefragt")
    check(chart.bars.allSatisfy { $0.average != nil } && !chart.bars.dropLast().contains(where: \.isPartial), "\(range): alle Balken gefüllt")
    check(chart.series.allPoints.allSatisfy { chart.window.contains($0.t) }, "\(range): Kurve bleibt in ihrem Fenster")
}

print("\n\(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
