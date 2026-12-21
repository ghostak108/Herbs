import Foundation

extension NotificationCoordinator {
    /// Läuft als `.task` der App: prüft alle 15 s, solange die App aktiv ist. Fragt nie nach Erlaubnis.
    func run(app: AppState) async {
        open = { app.selection = $0.section }
        await refreshAuthorization()
        while !Task.isCancelled {
            await evaluate(alarms: app.state?.alarms, autoDosing: app.state?.autoDosing, offline: app.connection == .disconnected)
            try? await Task.sleep(for: .seconds(15))
        }
    }
}
