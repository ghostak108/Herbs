import SwiftUI

@main struct HydroApp: App {
    @State private var appState: AppState
    @State private var link: ConnectionManager
    @State private var notifications = NotificationCoordinator(center: LocalNotificationCenter())
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppLog.note(.start, "App gestartet")
        #if os(iOS)
        HerbsNavigationBar.apply()
        #endif
        // Startet ohne Gerät; `ConnectionManager.start()` entscheidet über echtes oder simuliertes Gerät.
        let state = AppState(client: OfflineDeviceClient())
        _appState = State(initialValue: state)
        _link = State(initialValue: ConnectionManager(app: state))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(link)
                .environment(notifications)
                .task {
                    link.start()
                    appState.start()
                }
                // Prüft Benachrichtigungen, fragt aber nie nach Erlaubnis (nur der Schalter in den Einstellungen).
                .task { await notifications.run(app: appState, link: link) }
                .modifier(PauseReminderSync(notifications: notifications, app: appState))
                // Hintergrund: Live-Kanal beenden. Wieder aktiv: sofort neu verbinden (R1).
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background:
                        AppLog.note(.start, "Hintergrund")
                        appState.suspend()
                    case .active:
                        AppLog.note(.start, "aktiv")
                        appState.resume()
                        link.retryWhenActive()
                    default: break
                    }
                }
        }
    }
}
