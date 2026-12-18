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

print("\n\(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
