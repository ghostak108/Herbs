import SwiftUI

/// Hauptbereiche der App: Tabs auf dem iPhone, Sidebar auf dem Mac.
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

    var systemImage: String {
        switch self {
        case .home: "leaf.fill"
        case .care: "heart.fill"
        case .simpleHistory: "chart.xyaxis.line"
        case .messages: "bell.fill"
        case .dashboard: "gauge.with.dots.needle.bottom.50percent"
        case .history: "chart.xyaxis.line"
        case .control: "slider.horizontal.3"
        case .events: "list.bullet.rectangle"
        case .settings: "gearshape"
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .home: HomeView()
        case .care: CareView()
        case .simpleHistory: SimpleHistoryView()
        case .messages: MessagesView()
        case .dashboard: DashboardView()
        case .history: HistoryView()
        case .control: ControlView()
        case .events: EventsView()
        case .settings: SettingsView()
        }
    }
}
