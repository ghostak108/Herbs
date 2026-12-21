import SwiftUI

@main struct HydroApp: App {
    @State private var appState: AppState
    @State private var link: ConnectionManager
    @State private var notifications = NotificationCoordinator(center: LocalNotificationCenter())
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if os(iOS)
        HerbsNavigationBar.apply()
        #endif
        // Startet mit dem simulierten Gerät; `ConnectionManager.start()` wendet die gespeicherte Auswahl
        // (`deviceSource`: Mock oder echtes Gerät) an.
        let state = AppState(client: MockDeviceClient(autoDosingDemo: true))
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
                .task { await notifications.run(app: appState) }
                // Hintergrund: Live-Kanal beenden. Wieder aktiv: sofort neu verbinden (R1).
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background: appState.suspend()
                    case .active:
                        appState.resume()
                        link.retryIfDenied()
                    default: break
                    }
                }
        }
    }
}
