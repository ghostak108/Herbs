import Foundation

// Reine Datenaufbereitung für die Verlaufsansicht (nur Foundation, damit `Tests/` sie ohne UI kompiliert):
// Zeitraum, Zerlegung in lückenfreie Segmente und LTTB-Downsampling.

/// Wählbare Zeiträume. `resolution` = angefragte Bucket-Breite (API.md Abschnitt 5, Empfehlung für die App).
nonisolated enum HistoryRange: String, CaseIterable, Identifiable, Sendable {
    case hour, day, week, month

    var id: Self { self }

    var title: String {
        switch self {
        case .hour: "1 h"
        case .day: "24 h"
        case .week: "7 d"
        case .month: "30 d"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .hour: 3_600
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        }
    }

    /// Bucket-Breite `res` in Sekunden.
    var resolution: Int {
        switch self {
        case .hour: 10
        case .day: 300
        case .week: 1_800
        case .month: 3_600
        }
    }
}

/// Ein darstellbarer Punkt einer Messgröße (Bucket-Beginn und Aggregate).
nonisolated struct SeriesPoint: Sendable, Equatable, Identifiable {
    var t: Date
    var avg: Double
    var min: Double
    var max: Double

    var id: TimeInterval { t.timeIntervalSince1970 }
}

/// Zusammenhängender Abschnitt ohne Lücke. Zwischen zwei Segmenten fehlen Daten (`null`-Buckets).
nonisolated struct SeriesSegment: Sendable, Equatable, Identifiable {
    var id: Int
    var points: [SeriesPoint]
}

/// Aufbereitete Linie einer Messgröße.
nonisolated struct MetricSeries: Sendable, Equatable {
    var segments: [SeriesSegment]
    /// Punkte vor dem Downsampling.
    var rawCount: Int
    /// Punkte, die gezeichnet werden.
    var shownCount: Int

    var isEmpty: Bool { shownCount == 0 }
    var allPoints: [SeriesPoint] { segments.flatMap(\.points) }

    /// Nächster Punkt zur Zeit unter dem Finger; `nil` in einer Lücke. Ein Punkt gilt für seinen ganzen Bucket
    /// (`resolution` Sekunden ab `t`), so ist auch ein Einzelpunkt zwischen zwei Lücken zu treffen.
    func point(at date: Date, resolution: Int) -> SeriesPoint? {
        let width = TimeInterval(resolution)
        for segment in segments {
            guard let first = segment.points.first, let last = segment.points.last,
                  date >= first.t.addingTimeInterval(-width / 2), date <= last.t.addingTimeInterval(width) else { continue }
            return segment.points.min { abs($0.t.timeIntervalSince(date)) < abs($1.t.timeIntervalSince(date)) }
        }
        return nil
    }
}

nonisolated enum SeriesBuilder {
    /// Zerlegt die Antwort je Messgröße in Segmente (Lücken bleiben) und dünnt mit LTTB aus.
    /// Läuft im Hintergrund (`Task.detached`), daher ohne Zugriff auf Hauptthread-Zustand.
    static func build(response: HistoryResponse, metrics: [Metric], maxPoints: Int) -> [Metric: MetricSeries] {
        var result: [Metric: MetricSeries] = [:]
        for metric in metrics {
            let raw = segments(from: response.points, metric: metric)
            let rawCount = raw.reduce(0) { $0 + $1.points.count }
            let reduced = downsample(raw, maxPoints: maxPoints)
            result[metric] = MetricSeries(segments: reduced, rawCount: rawCount,
                                          shownCount: reduced.reduce(0) { $0 + $1.points.count })
        }
        return result
    }

    /// Ein fehlender Wert (`nil`) beendet das aktuelle Segment.
    static func segments(from points: [HistoryPoint], metric: Metric) -> [SeriesSegment] {
        var segments: [SeriesSegment] = []
        var current: [SeriesPoint] = []
        for point in points {
            if let a = point[metric], a.avg.isFinite {
                current.append(SeriesPoint(t: point.tUtc, avg: a.avg, min: a.min, max: a.max))
            } else if !current.isEmpty {
                segments.append(SeriesSegment(id: segments.count, points: current))
                current = []
            }
        }
        if !current.isEmpty { segments.append(SeriesSegment(id: segments.count, points: current)) }
        return segments
    }

    /// Verteilt das Punktebudget nach Segmentlänge. LTTB läuft je Segment, damit keine Lücke überbrückt wird.
    static func downsample(_ segments: [SeriesSegment], maxPoints: Int) -> [SeriesSegment] {
        let total = segments.reduce(0) { $0 + $1.points.count }
        guard total > maxPoints, maxPoints > 0 else { return segments }
        return segments.map { segment in
            let share = Swift.max(3, Int((Double(maxPoints) * Double(segment.points.count) / Double(total)).rounded()))
            return SeriesSegment(id: segment.id, points: LTTB.downsample(segment.points, threshold: share))
        }
    }
}

/// Gesprochene Kernaussage eines Diagramms (VoiceOver): Spanne, Lage zu den Grenzen, Lücken.
nonisolated enum ChartSpeech {
    /// `format` ist `nil`, wo der Standardmodus keine Zahlen nennt (`ValueRules.showsNumber`).
    static func core(_ series: MetricSeries, lower: Double?, upper: Double?, format: ((Double) -> String)?) -> String {
        let points = series.allPoints
        guard let low = points.map(\.min).min(), let high = points.map(\.max).max() else { return "Keine Daten" }
        var parts: [String] = []
        if let format { parts.append(format(low) == format(high) ? "Durchgehend \(format(low))." : "Zwischen \(format(low)) und \(format(high)).") }
        let below = lower.map { low < $0 } ?? false, above = upper.map { high > $0 } ?? false
        switch (below, above) {
        case (true, true): parts.append("Zeitweise unter der unteren und über der oberen Grenze.")
        case (true, false): parts.append("Zeitweise unter der unteren Grenze.")
        case (false, true): parts.append("Zeitweise über der oberen Grenze.")
        case (false, false): if lower != nil || upper != nil { parts.append("Immer innerhalb der Grenzen.") } else if format == nil { parts.append("Ohne festgelegten guten Bereich.") }
        }
        let gaps = series.segments.count - 1
        if gaps > 0 { parts.append(gaps == 1 ? "Eine Lücke ohne Daten." : "\(gaps) Lücken ohne Daten.") }
        return parts.joined(separator: " ")
    }
}

/// Largest-Triangle-Three-Buckets (Steinarsson 2013): behält erster und letzter Punkt, wählt je Bucket den Punkt,
/// der mit dem zuletzt gewählten und dem Mittelpunkt des nächsten Buckets das größte Dreieck bildet.
/// Bewertet wird `avg` über der Zeit; min/max der gewählten Punkte bleiben erhalten.
nonisolated enum LTTB {
    static func downsample(_ data: [SeriesPoint], threshold: Int) -> [SeriesPoint] {
        let n = data.count
        guard threshold >= 3, n > threshold else { return data }

        var sampled: [SeriesPoint] = [data[0]]
        sampled.reserveCapacity(threshold)
        let bucketSize = Double(n - 2) / Double(threshold - 2)
        var a = 0

        for i in 0..<(threshold - 2) {
            // Mittelpunkt des nächsten Buckets.
            let nextStart = Int((Double(i + 1) * bucketSize).rounded(.down)) + 1
            let nextEnd = Swift.min(Int((Double(i + 2) * bucketSize).rounded(.down)) + 1, n)
            var avgX = 0.0, avgY = 0.0
            for j in nextStart..<nextEnd {
                avgX += data[j].t.timeIntervalSince1970
                avgY += data[j].avg
            }
            let nextCount = Double(nextEnd - nextStart)
            avgX /= nextCount
            avgY /= nextCount

            // Aktueller Bucket.
            let start = Int((Double(i) * bucketSize).rounded(.down)) + 1
            let end = Int((Double(i + 1) * bucketSize).rounded(.down)) + 1
            let ax = data[a].t.timeIntervalSince1970
            let ay = data[a].avg

            var bestArea = -1.0
            var bestIndex = start
            for j in start..<end {
                let area = abs((ax - avgX) * (data[j].avg - ay) - (ax - data[j].t.timeIntervalSince1970) * (avgY - ay)) / 2
                if area > bestArea {
                    bestArea = area
                    bestIndex = j
                }
            }
            sampled.append(data[bestIndex])
            a = bestIndex
        }
        sampled.append(data[n - 1])
        return sampled
    }
}
