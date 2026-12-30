#if os(iOS)
import BackgroundTasks
import SwiftUI
import WidgetKit

/// Schreibt den Stand für das Widget (C83), solange die App läuft, und fragt ab und zu im Hintergrund nach.
@MainActor
final class WidgetSync {
    private let app: AppState
    private let link: ConnectionManager
    private let store: WidgetStore
    private var last: WidgetSnapshot?
    private let isOff: Bool

    init(app: AppState, link: ConnectionManager, store: WidgetStore = .shared) {
        self.app = app
        self.link = link
        self.store = store
        last = store.load()
        #if DEBUG
        // Oberflächentests sollen das echte Widget nicht verstellen.
        isOff = UITestMode.isOn
        if let demo = UITestMode.widgetDemo { if let snapshot = demo.snapshot { show(snapshot) } else { clear() } }
        #else
        isOff = false
        #endif
    }

    /// Neuer Stand vom Gerät. Nur frische Werte zählen: Reißt die Verbindung ab, bleibt der letzte echte Stand mit seiner Uhrzeit stehen.
    func update(leaving: Bool = false) {
        // Ohne Einstellungen fehlen die Grenzwerte, dann hieße alles „gut“.
        guard !isOff, app.dataStatus == .current, app.settings != nil, let taken = app.lastDataAt, let summary = app.homeSummary else { return }
        let new = WidgetSnapshot(summary, takenAt: taken, isSimulated: app.isSimulated)
        if WidgetWrites.isDue(old: last, new: new, leaving: leaving) { show(new) }
    }

    func linkChanged() {
        guard !isOff, let old = last, !WidgetWrites.keeps(old, link: link.state) else { return }
        clear()
    }

    private func clear() {
        last = nil
        store.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetRules.kind)
    }

    private func show(_ new: WidgetSnapshot) {
        guard store.save(new) else { return }
        last = new
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetRules.kind)
    }

    // MARK: Hintergrund (Versuch, Entscheidung 77)

    static let taskID = "de.noahsaenger.hydroapp.refresh"

    /// Bittet iOS um einen Moment im Hintergrund. Ob und wann er kommt, entscheidet iOS; ohne ihn wird das Widget nach 1 h grau.
    func scheduleRefresh() {
        guard !isOff, link.canReadOnce else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)      // im Simulator gibt es das nicht
    }

    /// Einmal nur lesend nachfragen. Klappt es nicht, bleibt der alte Stand stehen und altert weiter.
    func refreshInBackground() async {
        scheduleRefresh()
        guard let (state, settings) = await link.readOnce(), !Task.isCancelled else {
            AppLog.note(.connection, "Hintergrund: kein Stand")
            return
        }
        let summary = HomeRules.summary(state: state, thresholds: settings.thresholds, data: .current, phGuard: settings.phGuard,
                                        dosing: settings.autoDosing, schedules: settings.schedules.circulation)
        show(WidgetSnapshot(summary, takenAt: Date(), isSimulated: false))
        AppLog.note(.connection, "Hintergrund: neuer Stand")
    }
}

/// Hört auf neue Werte. Eigener Modifier, damit nur er bei jedem Stand neu rechnet, nicht die ganze App.
struct WidgetSyncing: ViewModifier {
    let sync: WidgetSync
    let app: AppState
    let link: ConnectionManager

    func body(content: Content) -> some View {
        content
            .onChange(of: app.lastDataAt) { sync.update() }
            .onChange(of: link.state, initial: true) { sync.linkChanged() }
    }
}

#if DEBUG
/// Fester Stand zum Ansehen des Widgets: `-UITestMode -WidgetDemo <Fall>`.
enum WidgetDemo: String {
    case good, notice, action, old, oldWarning, simulated, empty

    var snapshot: WidgetSnapshot? {
        var s = WidgetRules.sample(at: .now)
        switch self {
        case .good: break
        case .empty: return nil
        case .simulated: s.isSimulated = true
        case .old: s.takenAt = .now - 2 * 3600
        case .notice:
            (s.level, s.mood, s.headline, s.short, s.detail) = (.notice, .notice, "Wasser zu warm", "Nachsehen", "Wasser genug · 27 °C")
            (s.values[2].text, s.values[2].level) = ("zu warm", .notice)
        case .action, .oldWarning:
            (s.level, s.mood, s.headline, s.short, s.detail) = (.action, .action, "Wasser nachfüllen", "Wasser leer", "Der Tank ist leer")
            (s.values[0].text, s.values[0].level) = ("leer", .action)
            if self == .oldWarning { s.takenAt = .now - 24 * 3600 }
        }
        return s
    }
}
#endif
#endif
