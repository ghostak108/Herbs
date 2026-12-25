import Foundation

// Nährstoffe als Balken (C58): Durchschnitt je Abschnitt nach der Uhr des Geräts. Reine Logik ohne UI.

/// Ein Abschnitt des Balkendiagramms: zwei Stunden oder ein Kalendertag.
nonisolated struct HistoryBar: Sendable, Equatable, Identifiable {
    /// Platz im Diagramm, 0 = ganz links.
    var id: Int
    var start: Date
    var end: Date
    /// Durchschnitt der Messpunkte; `nil` = nichts aufgezeichnet, der Platz bleibt leer.
    var average: Double?
    /// Noch nicht vorbei oder weniger als die Hälfte aufgezeichnet: Der Durchschnitt kann sich ändern oder täuschen.
    var isPartial: Bool
}

nonisolated enum HistoryBars {
    /// Abschnitte bis `now`, ältester zuerst: 1 Tag = 12 zu 2 h, 7 Tage = 7, 30 Tage = 30. Gerechnet mit dem Kalender statt mit festen
    /// Sekunden: Bei der Zeitumstellung hat ein Tag 23 oder 25 Stunden. „1 h“ gibt es nur im Entwicklermodus, dort ohne Balken.
    static func intervals(range: HistoryRange, now: Date, timeZone: TimeZone) -> [DateInterval] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let edges: [Date]
        let count: Int
        switch range {
        case .hour: return []
        case .day:
            count = 12
            // Uhrzeiten statt „+2 h“, damit die Grenzen auch nach der Umstellung auf geraden Stunden liegen.
            edges = (-1...0).flatMap { offset in
                stride(from: 0, to: 24, by: 2).compactMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day(offset)) }
            } + [day(1)]
        case .week: (count, edges) = (7, (-6...1).map(day))
        case .month: (count, edges) = (30, (-29...1).map(day))
        }
        let all = zip(edges, edges.dropFirst()).compactMap { $0 < $1 ? DateInterval(start: $0, end: $1) : nil }
        return Array(all.filter { $0.start <= now }.suffix(count))
    }

    static func build(points: [SeriesPoint], range: HistoryRange, resolution: Int, now: Date, timeZone: TimeZone) -> [HistoryBar] {
        intervals(range: range, now: now, timeZone: timeZone).enumerated().map { index, span in
            // Halboffen: Ein Messpunkt gilt ab seinem Beginn, der auf der Grenze gehört zum nächsten Balken.
            let values = points.filter { $0.t >= span.start && $0.t < span.end }.map(\.avg)
            let recorded = Double(values.count * resolution) / span.duration
            return HistoryBar(id: index, start: span.start, end: span.end,
                              average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count),
                              isPartial: !values.isEmpty && (span.end > now || recorded < 0.5))
        }
    }

    /// Obere Kante der Skala. Unten steht immer null, sonst täuscht die Höhe der Balken.
    static func top(_ bars: [HistoryBar], threshold: Threshold?) -> Double {
        let high = [bars.compactMap(\.average).max(), threshold?.max, threshold?.min].compactMap(\.self).max() ?? 0
        return high > 0 ? high * 1.15 : 1
    }

    /// Welche Balken eine Beschriftung tragen, höchstens drei. Die Kurven nutzen dieselben (`timeMarks`).
    static func labelled(_ range: HistoryRange) -> [Int] {
        switch range {
        case .hour: []
        case .day: [2, 6, 10]
        case .week: [0, 3, 6]
        case .month: [4, 14, 24]
        }
    }

    /// Eine Zeitmarke unter einer Kurve.
    struct TimeMark: Sendable, Equatable {
        var date: Date
        var text: String
    }

    /// Marken der Kurven an denselben Stellen wie unter den Balken: Uhrzeiten am Beginn, Tage in ihrer Mitte, „heute“ beim letzten Wert.
    static func timeMarks(range: HistoryRange, now: Date, timeZone: TimeZone) -> [TimeMark] {
        let bars = build(points: [], range: range, resolution: range.resolution, now: now, timeZone: timeZone)
        return labelled(range).filter(bars.indices.contains).map { index in
            let bar = bars[index]
            let middle = bar.start.addingTimeInterval(bar.end.timeIntervalSince(bar.start) / 2)
            return TimeMark(date: range == .day ? bar.start : bar.end > now ? now : middle, text: label(bar, range: range, now: now, timeZone: timeZone))
        }
    }

    static func label(_ bar: HistoryBar, range: HistoryRange, now: Date, timeZone: TimeZone) -> String {
        let style = Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
        switch range {
        case .hour, .day: return "\(hour(bar.start, timeZone)) Uhr"
        case .week: return bar.start <= now && bar.end > now ? "heute" : bar.start.formatted(style.weekday(.abbreviated))
        case .month: return bar.start.formatted(style.day().month(.defaultDigits))
        }
    }

    /// Zeitangabe in der Blase und für VoiceOver: „So. 20.12.“ oder „20.12., 14 bis 16 Uhr“.
    static func spanText(_ bar: HistoryBar, range: HistoryRange, timeZone: TimeZone) -> String {
        let style = Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
        guard range == .day else { return bar.start.formatted(style.weekday(.abbreviated).day().month(.defaultDigits)) }
        let end = hour(bar.end, timeZone)
        return "\(bar.start.formatted(style.day().month(.defaultDigits))), \(hour(bar.start, timeZone)) bis \(end == 0 ? 24 : end) Uhr"
    }

    private static func hour(_ date: Date, _ timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: date)
    }

    /// Gesprochene Kernaussage: wie viele Abschnitte gut waren und was die anderen sagen.
    static func speech(_ bars: [HistoryBar], range: HistoryRange, threshold: Threshold?) -> String {
        let words = bars.compactMap { $0.average.map { ValueRules.reading($0, for: .ecMsCm, threshold: threshold) } }
        guard !words.isEmpty else { return "Keine Daten" }
        var order: [String] = []
        for word in words where !order.contains(word) { order.append(word) }
        var parts = order.map { word in "\(words.filter { $0 == word }.count)-mal \(word)" }
        let empty = bars.count - words.count
        if empty > 0 { parts.append("\(empty)-mal nichts aufgezeichnet") }
        return "\(bars.count) Balken, je \(range == .day ? "zwei Stunden" : "ein Tag"): \(parts.joined(separator: ", "))."
    }
}
