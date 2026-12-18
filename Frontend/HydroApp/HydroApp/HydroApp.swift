import SwiftUI

@main struct HydroApp: App {
    @State private var appState: AppState
    @State private var link: ConnectionManager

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
                .task {
                    link.start()
                    appState.start()
                }
        }
    }
}
