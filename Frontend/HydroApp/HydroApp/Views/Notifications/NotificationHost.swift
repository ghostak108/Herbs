import Foundation

extension NotificationCoordinator {
    /// Läuft als `.task` der App: prüft alle 15 s, solange die App aktiv ist. Fragt nie nach Erlaubnis.
    func run(app: AppState, link: ConnectionManager) async {
        open = { app.selection = $0.section }
        await refreshAuthorization()
        while !Task.isCancelled {
            // Ohne eingerichtetes Gerät gibt es nichts, was „nicht erreichbar“ sein könnte.
            // „Gestört“ zählt mit: Auch dann kommen keine Werte an, auf die sich eine Mitteilung stützen könnte.
            let offline = (app.connection == .disconnected || app.connection == .faulty) && link.state != .notSetUp
            await evaluate(alarms: app.state?.alarms, autoDosing: app.state?.autoDosing, offline: offline)
            try? await Task.sleep(for: .seconds(15))
        }
    }
}
