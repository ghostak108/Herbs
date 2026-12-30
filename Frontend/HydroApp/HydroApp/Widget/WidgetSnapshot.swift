import Foundation

/// Was die App dem Widget hinterlässt (C83). Bewusst wenig: kein Token, keine PIN, keine Adresse, kein Gerätename.
/// Gehört zu beiden Zielen, App und Widget.
nonisolated struct WidgetSnapshot: Codable, Sendable, Equatable {
    struct Value: Codable, Sendable, Equatable, Identifiable {
        var id: String
        /// Voller Name, nur gesprochen.
        var title: String
        var text: String
        var level: HomeLevel
        var symbol: String
    }

    var level: HomeLevel
    /// Stimmung der Pflanze (`HomeSummary.mood`).
    var mood: HomeLevel
    /// Kurze Aussage, höchstens `WidgetRules.maxHeadline` Zeichen.
    var headline: String
    /// Noch kürzer, höchstens `WidgetRules.maxShort` Zeichen: Vor der einzeiligen Fassung steht immer das Datum.
    var short: String
    /// Zeile unter der Aussage im rechteckigen Widget.
    var detail: String?
    var values: [Value]
    /// Wann dieser Stand vom Gerät ankam.
    var takenAt: Date
    var isSimulated: Bool
}

/// Alles, was im Widget zu lesen ist, für einen Zeitpunkt. Die Ansichten entscheiden nichts selbst.
nonisolated struct WidgetFace: Sendable, Equatable {
    enum Phase: Sendable { case empty, fresh, old }

    var phase: Phase
    var level: HomeLevel
    var mood: HomeLevel
    var headline: String
    /// Klein und mittel: eine oder zwei Zeilen unter der Aussage.
    var lines: [String]
    /// Rechteckig: Zeile 2 und 3.
    var detail: String
    var stand: String
    /// Einzeilig, die längste zuerst: Gezeigt wird die erste, die ganz passt. Alle nennen Zustand und Zeit.
    var inline: [String]
    var values: [WidgetSnapshot.Value]
    var isSimulated: Bool
    /// Aussage und Stand für VoiceOver, die Werte getrennt: Im mittleren Widget führen sie auf eine eigene Seite.
    var spoken: String
    var spokenValues: String
    var spokenAll: String { [spoken, spokenValues].filter { !$0.isEmpty }.joined(separator: " ") }

    /// Zustand immer auch als Zeichen: Getönt, durchsichtig und auf dem Sperrbildschirm gibt es keine Ampelfarbe.
    var symbol: String {
        switch phase {
        case .empty: "circle.dashed"
        case .old: "clock.fill"
        case .fresh:
            switch level {
            case .good: "checkmark.circle.fill"
            case .notice: "exclamationmark.circle.fill"
            case .action: "exclamationmark.triangle.fill"
            case .unknown: "circle.dashed"
            case .settling: "clock.arrow.circlepath"
            }
        }
    }
}

nonisolated enum WidgetRules {
    static let kind = "HerbsStatus"
    static let maxHeadline = 21
    static let maxShort = 11
    /// Danach ist der Stand alt und wird grau, auch wenn die App nie wieder läuft (Entscheidung 77: Abwägung, kein Messwert).
    static let maxAge: TimeInterval = 3600
    /// So weit darf ein Stand in der Zukunft liegen. Mehr heißt: Die Uhr wurde verstellt, das Alter ist unbekannt.
    static let clockSlack: TimeInterval = 60

    static func isFresh(_ takenAt: Date, at now: Date) -> Bool {
        let age = now.timeIntervalSince(takenAt)
        return age >= -clockSlack && age < maxAge
    }

    /// Zeitpunkte, zu denen das Widget anders aussehen muss, der erste ist `now`: grau werden, dann „gestern“, dann das Datum.
    /// iOS bekommt sie im Voraus und zeigt sie von selbst.
    static func moments(_ snapshot: WidgetSnapshot?, now: Date, timeZone: TimeZone = .current) -> [Date] {
        guard let snapshot else { return [now] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.startOfDay(for: snapshot.takenAt)
        let changes = [snapshot.takenAt.addingTimeInterval(maxAge)] + [1, 2].compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
        return [now] + changes.filter { $0 > now }.sorted()
    }

    /// „14:05“, „gestern 14:05“ oder „28.12.“: Eine Uhrzeit allein sähe am nächsten Tag wieder aktuell aus.
    static func timeText(_ date: Date, now: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        let p = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        let clock = String(format: "%02d:%02d", p.hour ?? 0, p.minute ?? 0)
        return switch days {
        case 0: clock
        case 1: "gestern \(clock)"
        default: "\(p.day ?? 0).\(p.month ?? 0)."
        }
    }

    static func face(_ snapshot: WidgetSnapshot?, at now: Date, timeZone: TimeZone = .current) -> WidgetFace {
        guard let s = snapshot else {
            // Gilt vor der Einrichtung genauso wie vor der ersten Verbindung.
            return WidgetFace(phase: .empty, level: .unknown, mood: .unknown, headline: "Noch kein Stand", lines: ["Öffne einmal Herbs"],
                              detail: "Öffne einmal Herbs", stand: "", inline: ["Noch kein Stand"], values: [], isSimulated: false,
                              spoken: "Herbs. Noch kein Stand. Öffne einmal die App.", spokenValues: "")
        }
        let time = timeText(s.takenAt, now: now, timeZone: timeZone)
        let stand = s.isSimulated ? "Simuliert · \(time)" : "Stand \(time)"
        let demo = s.isSimulated ? "Simuliertes Gerät, keine echten Werte. " : ""
        let spokenValues = s.values.map { "\($0.title) \($0.text)" }.joined(separator: ", ")

        if isFresh(s.takenAt, at: now) {
            return WidgetFace(phase: .fresh, level: s.level, mood: s.mood, headline: s.headline, lines: [stand],
                              detail: s.detail ?? "", stand: stand, inline: s.isSimulated ? ["Simuliert: \(s.headline) · \(time)", "Simuliert · \(time)"] : ["\(s.headline) · \(time)", "\(s.short) · \(time)"],
                              values: s.values, isSimulated: s.isSimulated,
                              spoken: "Herbs. \(demo)\(s.headline). Stand \(time).", spokenValues: spokenValues)
        }
        // Alt: nie grün, nie rot. Eine Warnung bleibt lesbar, aber als „zuletzt“.
        let calm = s.level == .good || s.level == .settling
        let last = calm ? "zuletzt gut" : "zuletzt: \(s.headline)"
        let values = s.values.map { value in
            var old = value
            old.level = .unknown
            return old
        }
        return WidgetFace(phase: .old, level: .unknown, mood: .unknown, headline: "Stand ist alt",
                          lines: calm && !s.isSimulated ? ["\(last) · \(time)"] : [last, stand],
                          // Neben „zuletzt: “ passen rechteckig rund 15 Zeichen.
                          detail: calm || s.headline.count <= 15 ? last : "zuletzt: \(s.short)", stand: stand,
                          inline: s.isSimulated ? ["Simuliert, alt · \(time)", "Simuliert · \(time)"]
                              : ["Stand ist alt · \(time)", "Stand alt · \(time)", "Alt · \(time)"],
                          values: values, isSimulated: s.isSimulated,
                          spoken: "Herbs. \(demo)Stand ist alt, \(time). \(last).", spokenValues: spokenValues.isEmpty ? "" : "Zuletzt: \(spokenValues)")
    }

    /// Beispiel für die Widget-Auswahl von iOS, solange es noch keinen echten Stand gibt.
    static func sample(at now: Date) -> WidgetSnapshot {
        WidgetSnapshot(level: .good, mood: .good, headline: "Alles gut", short: "Alles gut", detail: "Wasser genug · 20 °C", values: [
            .init(id: "level_pct", title: "Wasser", text: "genug", level: .good, symbol: "drop.fill"),
            .init(id: "ec_mS_cm", title: "Nährstoffe", text: "gut", level: .good, symbol: "leaf.fill"),
            .init(id: "water_temp_C", title: "Wassertemperatur", text: "20 °C", level: .good, symbol: "thermometer.medium"),
            .init(id: "lux", title: "Licht", text: "an", level: .good, symbol: "sun.max.fill"),
        ], takenAt: now, isSimulated: false)
    }
}

/// Wohin ein Tipp aufs Widget führt. Das Schema ist absichtlich nicht angemeldet: iOS reicht Widget-Adressen immer an die eigene App,
/// andere Apps und Webseiten können sie so nicht öffnen.
nonisolated enum WidgetLink: String, CaseIterable {
    case start, values

    static let scheme = "herbs-widget"
    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme, let host = url.host(), let link = WidgetLink(rawValue: host) else { return nil }
        self = link
    }
}

/// Eine Datei im gemeinsamen Ordner von App und Widget.
nonisolated struct WidgetStore: Sendable {
    let url: URL?

    static let appGroup = "group.de.noahsaenger.hydroapp"
    static var shared: WidgetStore {
        #if os(iOS)
        WidgetStore(url: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appending(path: "widget.json"))
        #else
        WidgetStore(url: nil)      // am Mac gibt es kein Widget
        #endif
    }

    /// `nil` auch bei unlesbarer Datei: lieber „Noch kein Stand“ als geraten.
    func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// `false`, wenn nichts geschrieben wurde.
    @discardableResult
    func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    func clear() {
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}
