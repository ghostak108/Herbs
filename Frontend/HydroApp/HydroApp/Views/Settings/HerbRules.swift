import Foundation

/// Die sechs Küchenkräuter (Entscheidung 22). `rawValue` steht im Speicher: nie umbenennen.
nonisolated enum Herb: String, CaseIterable, Identifiable, Sendable {
    case basil, peppermint, rosemary, thyme, dill, oregano

    var id: String { rawValue }

    var name: String {
        switch self {
        case .basil: "Basilikum"
        case .peppermint: "Pfefferminze"
        case .rosemary: "Rosmarin"
        case .thyme: "Thymian"
        case .dill: "Dill"
        case .oregano: "Oregano"
        }
    }
}

/// Ein Tag im Kalender ohne Uhrzeit („2026-12-11“). Bewusst kein `Date`: Das wäre ein Zeitpunkt, und auf Reisen
/// oder bei der Zeitumstellung läge er plötzlich an einem anderen Tag.
nonisolated struct HerbDay: Codable, Equatable, Sendable {
    let year: Int, month: Int, day: Int

    init(_ date: Date, timeZone: TimeZone = .current) {
        let parts = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// `nil`, wenn der Text kein echter Tag ist (auch „2026-02-30“).
    init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2],
              DateComponents(calendar: Self.calendar(.gmt), year: y, month: m, day: d).isValidDate else { return nil }
        (year, month, day) = (y, m, d)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let value = HerbDay(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "kein Tag")
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Mittag dieses Tages, für den `DatePicker`: Mitternacht gibt es bei manchen Zeitumstellungen nicht.
    func noon(timeZone: TimeZone = .current) -> Date {
        Self.calendar(timeZone).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    /// Kalendertage bis `other`. In UTC hat jeder Tag 24 Stunden, die Zeitumstellung spielt keine Rolle.
    func days(until other: HerbDay) -> Int {
        Self.calendar(.gmt).dateComponents([.day], from: noon(timeZone: .gmt), to: other.noon(timeZone: .gmt)).day ?? 0
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Ein Kraut im Turm. `kind` bleibt Text: Ein Kraut aus einer neueren App-Version geht so nicht verloren.
nonisolated struct PlantedHerb: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var kind: String
    var planted: HerbDay

    var herb: Herb? { Herb(rawValue: kind) }
    var name: String { herb?.name ?? "Anderes Kraut" }
}

/// Regeln zu „Meine Kräuter“ (C82), ohne Oberfläche und getestet in `run-settings-tests.sh`.
nonisolated enum HerbRules {
    static let storageKey = "myHerbs"
    /// Hierhin wandert ein Stand, den diese Version nicht lesen kann, bevor er überschrieben wird.
    static let unreadableKey = "myHerbs.unreadable"

    private struct Stored: Codable {
        var version = 1
        var herbs: [PlantedHerb]
    }

    /// „Heute eingesetzt“, „1 Tag im Turm“, „18 Tage im Turm“. Liegt der Tag in der Zukunft (Uhr verstellt), gilt heute.
    static func ageText(planted: HerbDay, today: HerbDay) -> String {
        switch max(0, planted.days(until: today)) {
        case 0: "Heute eingesetzt"
        case 1: "1 Tag im Turm"
        case let days: "\(days) Tage im Turm"
        }
    }

    static func load(from defaults: UserDefaults) -> [PlantedHerb] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        if let stored = try? JSONDecoder().decode(Stored.self, from: data) { return stored.herbs }
        defaults.set(data, forKey: unreadableKey)
        return []
    }

    static func save(_ herbs: [PlantedHerb], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(Stored(herbs: herbs)) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
