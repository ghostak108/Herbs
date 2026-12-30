import SwiftUI

/// Beobachtbarer Halter des „gelesen“-Zustands der Meldungen (Q5b). Die Regeln liegen in `MessagesRules`;
/// dieser Speicher kapselt nur UserDefaults und macht Badge und Liste gemeinsam beobachtbar.
@MainActor
@Observable
final class MessageReadStore {
    private(set) var state: MessageReadState
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = MessagesRules.load(from: defaults)
    }

    func markRead(_ event: DeviceEvent) { update(MessagesRules.markRead(event, in: state)) }

    func markAllRead(_ events: [DeviceEvent]) { update(MessagesRules.markAllRead(events, in: state)) }

    /// Räumt Einträge für nicht mehr gelieferte Meldungen auf. Bei leerer Liste nichts tun: sie kann nur
    /// „noch nicht geladen“ heißen und würde sonst den gespeicherten Zustand verwerfen.
    func prune(_ events: [DeviceEvent]) {
        guard !events.isEmpty else { return }
        update(MessagesRules.pruned(state, events: events))
    }

    func isRead(_ event: DeviceEvent) -> Bool { MessagesRules.isRead(event, in: state) }

    func unreadImportantCount(_ events: [DeviceEvent]) -> Int { MessagesRules.unreadImportantCount(events, state: state) }

    func unreadCount(_ events: [DeviceEvent]) -> Int { MessagesRules.unreadCount(events, state: state) }

    /// Gibt es „Alles gelesen“? Erst wenn alles geladen ist: „gelesen“ gilt bis zu einem Zeitpunkt und träfe sonst auch, was noch fehlt.
    func offersMarkAll(_ app: AppState) -> Bool { app.hasAllEvents && unreadCount(app.recentEvents) > 0 }

    private func update(_ next: MessageReadState) {
        guard next != state else { return }
        state = next
        MessagesRules.save(next, to: defaults)
    }
}
