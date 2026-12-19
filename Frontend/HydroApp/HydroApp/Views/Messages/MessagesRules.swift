import Foundation

// Verwaltung der Meldungen im Standardmodus (Q5a): Schweregrad, lokaler „gelesen“-Zustand, Zählung ungelesener
// wichtiger Meldungen, Sortierung und Ziel je Meldung. Reine Funktionen ohne UI; die Texte kommen weiter aus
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
}

/// Lokaler „gelesen“-Zustand: alles bis `readUntil` gilt als gelesen, dazu einzelne Meldungs-IDs.
nonisolated struct MessageReadState: Codable, Equatable, Sendable {
    var readUntil: Date?
    var readIDs: Set<String> = []

    static let empty = MessageReadState()
}

nonisolated enum MessagesRules {
    // MARK: Schweregrad

    static func severity(of event: DeviceEvent) -> MessageSeverity {
        // Die Sicherheitspause ist immer wichtig, unabhängig davon, wie die Darstellung sie einstuft.
        if event.type == "failsafe_entered" { return .important }
        switch MessageRules.presentation(for: event).level {
        case .action: return .important
        case .notice: return .hint
        case .good, .unknown: return .info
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
            case .ecMsCm, .waterTempC, .ph: return code.hasPrefix("sensor_error:") ? .home : .history
            default: return .home // Licht und Luft haben keinen einfachen Verlauf
            }
        case "dosing_started", "dosing_finished", "circulation_changed", "failsafe_entered", "failsafe_left":
            return .care
        case "settings_changed":
            return .settings
        default:
            return nil
        }
    }

    // MARK: Gelesen

    static func isRead(_ event: DeviceEvent, in state: MessageReadState) -> Bool {
        if let until = state.readUntil, event.tUtc <= until { return true }
        return state.readIDs.contains(event.id)
    }

    static func markRead(_ event: DeviceEvent, in state: MessageReadState) -> MessageReadState {
        guard !isRead(event, in: state) else { return state }
        var next = state
        next.readIDs.insert(event.id)
        return next
    }

    /// „Alles gelesen“: hebt die Grenze auf die neueste Meldung an und leert die Einzelliste (sie ist dann überflüssig).
    static func markAllRead(_ events: [DeviceEvent], in state: MessageReadState) -> MessageReadState {
        guard let newest = events.map(\.tUtc).max() else { return state }
        let until = max(newest, state.readUntil ?? newest)
        // Einzelne IDs oberhalb der Grenze gibt es nicht (alles Neueste ist gelesen): Liste leeren.
        return MessageReadState(readUntil: until, readIDs: [])
    }

    /// Einträge für Meldungen, die das Gerät nicht mehr liefert, verlieren ihre Bedeutung: aufräumen, damit der
    /// gespeicherte Zustand nicht ewig wächst. Die Grenze `readUntil` bleibt, sie ist nur ein Datum.
    static func pruned(_ state: MessageReadState, events: [DeviceEvent]) -> MessageReadState {
        let live = Set(events.map(\.id))
        var next = state
        next.readIDs = state.readIDs.intersection(live)
        return next
    }

    // MARK: Zählung und Sortierung

    static func unreadImportantCount(_ events: [DeviceEvent], state: MessageReadState) -> Int {
        events.filter { severity(of: $0) == .important && !isRead($0, in: state) }.count
    }

    static func unreadCount(_ events: [DeviceEvent], state: MessageReadState) -> Int {
        events.filter { !isRead($0, in: state) }.count
    }

    /// Wichtig zuerst, dann Hinweis, dann Info; innerhalb einer Stufe die neueste zuerst. Bei gleicher Zeit
    /// entscheidet die ID, damit die Reihenfolge stabil bleibt.
    static func sorted(_ events: [DeviceEvent]) -> [DeviceEvent] {
        events.sorted { a, b in
            let sa = severity(of: a), sb = severity(of: b)
            if sa != sb { return sa > sb }
            if a.tUtc != b.tUtc { return a.tUtc > b.tUtc }
            return a.id < b.id
        }
    }

    /// Zwei Gruppen für Q5b: „Wichtig“ (nur ungelesene wichtige oben, damit Erledigtes nicht dauernd oben klebt)
    /// und „Weitere“ (alles übrige, nach Tagen weiter über `EventRules.groupedByDay` gruppierbar).
    static func groups(_ events: [DeviceEvent], state: MessageReadState) -> (important: [DeviceEvent], others: [DeviceEvent]) {
        let ordered = sorted(events)
        let important = ordered.filter { severity(of: $0) == .important && !isRead($0, in: state) }
        let ids = Set(important.map(\.id))
        let others = ordered.filter { !ids.contains($0.id) }.sorted { $0.tUtc > $1.tUtc }
        return (important, others)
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
