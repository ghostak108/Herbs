import Foundation

// Verwaltung der Meldungen im Standardmodus (Q5a): Schweregrad, lokaler „gelesen“-Zustand, Zählung ungelesener
// wichtiger Meldungen und Ziel je Meldung. Reine Funktionen ohne UI; die Texte kommen weiter aus
// `MessageRules`. Die Oberfläche (Gruppen, Badge, Tippen) folgt in Q5b.

/// Dringlichkeit einer Meldung. Immer mit Symbol und Wort zeigen, nie nur über die Farbe.
nonisolated enum MessageSeverity: Int, Sendable, Comparable, Hashable, CaseIterable {
    case info, hint, important

    static func < (a: MessageSeverity, b: MessageSeverity) -> Bool { a.rawValue < b.rawValue }

    /// Wort für Anzeige und VoiceOver.
    var word: String {
        switch self {
        case .info: "Info"
        case .hint: "Hinweis"
        case .important: "Wichtig"
        }
    }
}

/// Wohin eine Meldung beim Tippen führt. Bewusst eigener Typ statt `AppSection`: die Regeln bleiben ohne Views
/// testbar; Q5b ordnet das Ziel dem Tab zu (`home` → Start, `care` → Pflege, `history` → Verlauf, `settings`).
nonisolated enum MessageDestination: Sendable, Hashable {
    case home, care, history, settings

    /// Beschriftung des Knopfs dorthin.
    var buttonTitle: String {
        switch self {
        case .home: "Zum Start"
        case .care: "Zur Pflege"
        case .history: "Zum Verlauf"
        case .settings: "Zu den Einstellungen"
        }
    }
}

/// Kopfkarte: was gerade gilt, aus derselben Quelle wie Start (C63). Was war, steht darunter im Zeitstrahl.
nonisolated struct MessagesHead: Equatable, Sendable {
    var level: HomeLevel
    /// Stimmung der Pflanze.
    var mood: HomeLevel
    var title: String
    var word: String
    var detail: String?
    var button: Button?

    enum Button: Equatable, Sendable {
        /// Hilfe zur Ursache.
        case help(HomeAction)
        case go(MessageDestination)
    }
}

/// Lokaler „gelesen“-Zustand: alles bis `readUntil` gilt als gelesen, dazu einzelne Meldungs-IDs.
nonisolated struct MessageReadState: Codable, Equatable, Sendable {
    var readUntil: Date?
    var readIDs: Set<String> = []

    static let empty = MessageReadState()
}

nonisolated enum MessagesRules {
    // MARK: Kopfkarte

    /// `nil`: noch nichts bekannt. Ohne lesbaren Zustand sagt die Karte, warum, auch wenn es nie einen gab.
    static func head(summary: HomeSummary?, data: DataStatus) -> MessagesHead? {
        if let notice = HomeRules.notCurrent(data) {
            return MessagesHead(level: .unknown, mood: .unknown, title: notice.headline, word: "Stand unbekannt", detail: notice.hint)
        }
        guard let summary else { return nil }
        guard summary.level != .good, summary.level != .settling else {
            return MessagesHead(level: .good, mood: summary.mood, title: "Alles ruhig", word: "Nichts offen", detail: "du musst nichts tun")
        }
        let button: MessagesHead.Button = switch summary.action {
        case .alarmHelp, .blockHelp: .help(summary.action!)
        case .resumePump, .choosePlan: .go(.care)
        case nil: .go(.home)
        }
        return MessagesHead(level: summary.level, mood: summary.mood, title: summary.headline, word: HomeRules.badge(summary), detail: summary.hint, button: button)
    }

    // MARK: Schweregrad

    static func severity(of event: DeviceEvent) -> MessageSeverity {
        // Die Sicherheitspause ist immer wichtig, unabhängig davon, wie die Darstellung sie einstuft.
        if event.type == "failsafe_entered" { return .important }
        switch MessageRules.presentation(for: event).level {
        case .action: return .important
        case .notice: return .hint
        case .good, .unknown, .settling: return .info
        }
    }

    // MARK: Ziel

    /// Passende Stelle in der App; `nil` = kein sinnvolles Ziel (z. B. unbekannter Typ), die Zeile bleibt ohne Tippen.
    static func destination(of event: DeviceEvent) -> MessageDestination? {
        switch event.type {
        case "alarm_raised", "alarm_cleared":
            let code = event.data["code"]?.string ?? ""
            guard let metric = AlarmText.metric(of: code) else { return .home }
            switch metric {
            case .levelPct: return .care // Tank → Pflege
            case .ecMsCm, .waterTempC, .airTempC, .airHumidityPct, .lux: return code.hasPrefix("sensor_error:") ? .home : .history
            default: return .home // Säuregrad, Luftdruck und Wasserstand haben keinen einfachen Verlauf; die Karte „Säuregrad“ steht auf Start
            }
        case "dosing_started", "dosing_finished", "auto_dose_started", "auto_dose_finished", "auto_dosing_blocked",
             "circulation_changed", "failsafe_entered", "failsafe_left":
            return .care
        case "settings_changed":
            return .settings
        default:
            return nil
        }
    }

    // MARK: Auswahl

    /// Was der Standardmodus zeigt: alles außer dem Alltag nach Plan (`isRoutine`), der die Liste füllen würde, und ohne die
    /// Begleiter eines Notprogramms. Von Hand geschaltet und Trockenlaufschutz bleiben. Die Ereignisliste (Entwicklermodus) zeigt alles.
    static func listed(_ events: [DeviceEvent]) -> [DeviceEvent] {
        let entered = events.filter { $0.type == "failsafe_entered" }.map(\.tUtc), left = events.filter { $0.type == "failsafe_left" }.map(\.tUtc)
        return events.filter { !$0.isRoutine && !follows($0, entered: entered, left: left) }
    }

    /// So lange wartet das Gerät nach dem Einschalten auf die Uhrzeit, bevor das Notprogramm beginnt (API.md Abschnitt 6).
    private static let failsafeWait: TimeInterval = 120

    /// Ein Notprogramm meldet das Gerät mehrfach: Beginn, zwei Warnungen und jede Schaltung der Pumpe. Eine Ursache, eine Meldung (C63).
    /// Fehlt der Beginn in der Liste, bleibt alles stehen: Es darf nie ganz verschwinden.
    private static func follows(_ event: DeviceEvent, entered: [Date], left: [Date]) -> Bool {
        func near(_ dates: [Date]) -> Bool { dates.contains { abs($0.timeIntervalSince(event.tUtc)) <= failsafeWait } }
        switch event.type {
        case "circulation_changed": return !entered.isEmpty && event.data["reason"]?.string == CirculationReason.failsafe.rawValue
        case "alarm_raised", "alarm_cleared":
            guard ["failsafe_active", "time_not_set"].contains(event.data["code"]?.string ?? "") else { return false }
            return near(event.type == "alarm_raised" ? entered : left)
        default: return false
        }
    }

    // MARK: Gelesen

    /// Die Grenze `readUntil` gilt nur für echte Uhrzeiten: Ein Zeitstempel von 1970 läge immer davor, die Meldung
    /// wäre nie als neu zu sehen. Solche Meldungen zählen nur über ihre Kennung.
    static func isRead(_ event: DeviceEvent, in state: MessageReadState) -> Bool {
        if let until = state.readUntil, event.tUtc.isDeviceTimeSet, event.tUtc <= until { return true }
        return state.readIDs.contains(event.id)
    }

    static func markRead(_ event: DeviceEvent, in state: MessageReadState) -> MessageReadState {
        guard !isRead(event, in: state) else { return state }
        var next = state
        next.readIDs.insert(event.id)
        return next
    }

    /// „Alles gelesen“: hebt die Grenze auf die neueste Meldung an. In der Einzelliste bleiben nur Meldungen ohne
    /// gültige Uhrzeit, alle anderen deckt die Grenze ab.
    static func markAllRead(_ events: [DeviceEvent], in state: MessageReadState) -> MessageReadState {
        guard !events.isEmpty else { return state }
        let until = (events.map(\.tUtc).filter(\.isDeviceTimeSet) + [state.readUntil].compactMap { $0 }).max()
        return MessageReadState(readUntil: until, readIDs: Set(events.filter { !$0.tUtc.isDeviceTimeSet }.map(\.id)))
    }

    /// Einträge für Meldungen, die das Gerät nicht mehr liefert, verlieren ihre Bedeutung: aufräumen, damit der
    /// gespeicherte Zustand nicht ewig wächst. Die Grenze `readUntil` bleibt, sie ist nur ein Datum.
    static func pruned(_ state: MessageReadState, events: [DeviceEvent]) -> MessageReadState {
        let live = Set(events.map(\.id))
        var next = state
        next.readIDs = state.readIDs.intersection(live)
        return next
    }

    // MARK: Zählung

    /// Zählt nur, was die Liste auch zeigt, sonst stünde am Tab eine Zahl ohne Meldung dazu.
    static func unreadImportantCount(_ events: [DeviceEvent], state: MessageReadState) -> Int {
        listed(events).filter { severity(of: $0) == .important && !isRead($0, in: state) }.count
    }

    static func unreadCount(_ events: [DeviceEvent], state: MessageReadState) -> Int {
        listed(events).filter { !isRead($0, in: state) }.count
    }

    // MARK: Speichern (dünne Hülle um UserDefaults, getrennt testbar)

    static let storageKey = "messages.readState"

    static func load(from defaults: UserDefaults = .standard) -> MessageReadState {
        guard let data = defaults.data(forKey: storageKey),
              let state = try? JSONDecoder().decode(MessageReadState.self, from: data) else { return .empty }
        return state
    }

    static func save(_ state: MessageReadState, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: storageKey) }
    }
}
