import Foundation

/// Hauptbereiche der App: Tabs auf dem iPhone, Seitenleiste auf Mac und iPad. Die Ansichten dazu stehen in `ContentView`,
/// damit die Zuordnung ohne UI testbar bleibt.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case home, care, simpleHistory, messages, dashboard, history, control, events, settings

    var id: Self { self }

    /// Bereiche, die der Modus anzeigt. Standard: Start, Pflege, Verlauf, Meldungen, Einstellungen (alles in
    /// Alltagssprache). Entwickler: die bisherigen Ansichten Dashboard, Verlauf, Steuerung, Ereignisse (plus
    /// „Diagnose“ in Phase 14).
    static func sections(for mode: AppMode) -> [AppSection] {
        switch mode {
        case .standard: [.home, .care, .simpleHistory, .messages, .settings]
        case .developer: [.dashboard, .history, .control, .events, .settings]
        }
    }

    var title: String {
        switch self {
        case .home: "Start"
        case .care: "Pflege"
        case .simpleHistory: "Verlauf"
        case .messages: "Meldungen"
        case .dashboard: "Dashboard"
        case .history: "Verlauf"
        case .control: "Steuerung"
        case .events: "Ereignisse"
        case .settings: "Einstellungen"
        }
    }

    /// Umriss; die gefüllte Fassung für den gewählten Tab setzt `ContentView`.
    var systemImage: String {
        switch self {
        case .home: "leaf"
        case .care: "heart"
        case .simpleHistory: "chart.xyaxis.line"
        case .messages: "bell"
        case .dashboard: "gauge.with.dots.needle.bottom.50percent"
        case .history: "chart.xyaxis.line"
        case .control: "slider.horizontal.3"
        case .events: "list.bullet.rectangle"
        case .settings: "gearshape"
        }
    }
}

extension AppSection {
    /// `section`, falls der Modus diesen Bereich hat, sonst sein erster. So bleibt nie ein leerer Tab stehen.
    static func valid(_ section: AppSection, for mode: AppMode) -> AppSection {
        let allowed = sections(for: mode)
        return allowed.contains(section) ? section : allowed[0]
    }
}

extension MessageDestination {
    /// Tab, zu dem eine Meldung oder Mitteilung beim Antippen führt; es gibt ihn im jeweiligen Modus immer.
    func section(for mode: AppMode) -> AppSection {
        switch (self, mode) {
        case (.home, .standard): .home
        case (.care, .standard): .care
        case (.history, .standard): .simpleHistory
        // Das Dashboard zeigt Alarme, Füllstand und beide Pumpen.
        case (.home, .developer), (.care, .developer): .dashboard
        case (.history, .developer): .history
        case (.settings, _): .settings
        }
    }
}
