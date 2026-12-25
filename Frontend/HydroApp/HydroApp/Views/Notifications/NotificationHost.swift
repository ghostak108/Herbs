import SwiftUI

extension NotificationCoordinator {
    /// Läuft als `.task` der App: prüft alle 15 s, solange die App aktiv ist. Fragt nie nach Erlaubnis.
    func run(app: AppState, link: ConnectionManager) async {
        open = { app.selection = $0.section(for: .stored) }
        await refreshAuthorization()
        while !Task.isCancelled {
            // Ohne eingerichtetes Gerät gibt es nichts, was „nicht erreichbar“ sein könnte.
            // „Gestört“ zählt mit: Auch dann kommen keine Werte an, auf die sich eine Mitteilung stützen könnte.
            let offline = (app.connection == .disconnected || app.connection == .faulty) && link.state != .notSetUp
            await evaluate(alarms: app.state?.alarms, autoDosing: app.state?.autoDosing, offline: offline)
            await syncPause(app: app)
            try? await Task.sleep(for: .seconds(15))
        }
    }

    func syncPause(app: AppState) async {
        guard app.dataStatus == .current, let circulation = app.state?.actuators.circulation else { return }
        await syncPause(paused: circulation.mode == .off,
                        remaining: CareRules.pauseRemaining(circulation, receivedAt: app.lastDataAt, now: Date()))
    }
}

/// Plant sofort nach jeder Änderung an der Pumpe, damit die Erinnerung steht, auch wenn die App gleich
/// geschlossen wird. Eigener Modifier: Nur er hängt am Gerätezustand, nicht die ganze App.
struct PauseReminderSync: ViewModifier {
    let notifications: NotificationCoordinator
    let app: AppState

    func body(content: Content) -> some View {
        content.onChange(of: app.state?.actuators.circulation) {
            Task { await notifications.syncPause(app: app) }
        }
    }
}
