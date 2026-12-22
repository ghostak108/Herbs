import SwiftUI

/// Wurzelansicht: Tabs auf dem iPhone/iPad, Sidebar auf dem Mac.
struct ContentView: View {
    @Environment(AppState.self) private var app
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(WelcomeRules.seenKey) private var welcomeSeen = false
    @State private var readStore = MessageReadStore()

    /// Ungelesene wichtige Meldungen fürs Badge am Tab (0 = kein Badge).
    private var unreadImportant: Int { readStore.unreadImportantCount(app.recentEvents) }

    var body: some View {
        @Bindable var app = app
        let sections = AppSection.sections(for: appMode)

        Group {
        #if os(macOS)
        NavigationSplitView {
            List(sections, selection: Binding<AppSection?>(
                get: { app.selection },
                set: { if let new = $0 { app.selection = new } }
            )) { section in
                Label(section.title, systemImage: section.systemImage)
                    .badge(section == .messages ? unreadImportant : 0)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
        } detail: {
            SectionContainer(section: app.selection).id(app.selection)
        }
        #else
        TabView(selection: $app.selection) {
            ForEach(sections) { section in
                SectionContainer(section: section)
                    .tabItem { Label(section.title, systemImage: section.systemImage) }
                    .badge(section == .messages ? unreadImportant : 0)
                    .tag(section)
            }
        }
        // Tab-Leiste im Herbs-Look: Papierfläche (hell/dunkel) statt Systemmaterial, Haptik beim Wechsel.
        .toolbarBackground(HerbsColors.paper, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .hapticOnChange(app.selection)
        #endif
        }
        .tint(HydroColors.green)
        .environment(readStore)
        .modifier(FirstRunCover(isPresented: Binding(get: { !welcomeSeen || app.showSetup },
                                                     set: { if !$0 { welcomeSeen = true; app.showSetup = false } }),
                                startInSetup: welcomeSeen))
        // Fällt der gewählte Bereich im neuen Modus weg (oder passt der Startwert nicht zum Modus), zum ersten.
        .onChange(of: appMode) { _, _ in
            if !sections.contains(app.selection), let first = sections.first { app.selection = first }
        }
        .onAppear {
            if !sections.contains(app.selection), let first = sections.first { app.selection = first }
        }
    }
}

/// Navigationsrahmen mit Titel und Verbindungsanzeige für jeden Bereich.
private struct SectionContainer: View {
    let section: AppSection

    var body: some View {
        NavigationStack {
            section.destination
                .navigationTitle(section.title)
                .toolbar {
                    ToolbarItem(placement: .automatic) { ConnectionBadge() }
                }
        }
        .fadeInOnAppear()
    }
}

/// Kleine Statusanzeige: live / nur REST / getrennt. Beim simulierten Gerät steht nie „live“, sondern „Simuliert“.
struct ConnectionBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(color)
            // Reiner Text in der Glas-Pille der Werkzeugleiste bekommt vom System keinen Innenabstand.
            .padding(.horizontal, 8)
            .accessibilityLabel(app.isSimulated ? "Simuliertes Gerät, keine echten Werte. Verbindung: \(app.connection.title)"
                                                : "Verbindung: \(app.connection.title)")
    }

    private var title: String {
        guard app.isSimulated else { return app.connection.title }
        return app.connection == .live ? "Simuliert" : "Simuliert: \(app.connection.title)"
    }

    private var symbol: String {
        switch app.connection {
        case .live where app.isSimulated: "wand.and.stars"
        case .live: "dot.radiowaves.left.and.right"
        case .restOnly: "network"
        case .faulty: "exclamationmark.triangle"
        case .disconnected: "wifi.slash"
        }
    }

    private var color: Color {
        switch app.connection {
        case .live where app.isSimulated: HydroColors.indigo
        case .live: .green
        case .restOnly, .faulty: .orange
        case .disconnected: .red
        }
    }
}

#Preview {
    ContentView()
        .environment(AppState(client: MockDeviceClient(autoDosingDemo: true)))
}

/// Zeigt Willkommen und die Einrichtung vollflächig (iPhone/iPad) bzw. als Fenster-Blatt (Mac).
/// `startInSetup`: Einrichtung direkt öffnen (Wiederholung aus den Einstellungen), sonst erst Willkommen.
private struct FirstRunCover: ViewModifier {
    @Binding var isPresented: Bool
    let startInSetup: Bool

    func body(content: Content) -> some View {
        #if os(macOS)
        content.sheet(isPresented: $isPresented) {
            FirstRunView(startInSetup: startInSetup) { isPresented = false }.frame(minWidth: 420, minHeight: 640)
        }
        #else
        content.fullScreenCover(isPresented: $isPresented) { FirstRunView(startInSetup: startInSetup) { isPresented = false } }
        #endif
    }
}

/// Willkommen → Einrichtung in einer Abdeckung (zwei Abdeckungen nacheinander öffnen sich unzuverlässig).
private struct FirstRunView: View {
    let startInSetup: Bool
    let close: () -> Void
    @State private var setup: Bool

    init(startInSetup: Bool, close: @escaping () -> Void) {
        self.startInSetup = startInSetup
        self.close = close
        _setup = State(initialValue: startInSetup)
    }

    var body: some View {
        ZStack {
            if setup {
                SetupView { _ in close() }.transition(.move(edge: .trailing))
            } else {
                WelcomeView { startSetup in if startSetup { setup = true } else { close() } }.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.4), value: setup)
    }
}
