import SwiftUI

/// Wurzelansicht: Tabs auf dem iPhone/iPad, Sidebar auf dem Mac.
struct ContentView: View {
    @Environment(AppState.self) private var app
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(WelcomeRules.seenKey) private var welcomeSeen = false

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
        .modifier(WelcomeCover(isPresented: Binding(get: { !welcomeSeen }, set: { if !$0 { welcomeSeen = true } })) { openSettings in
            welcomeSeen = true
            if openSettings { app.selection = .settings }
        })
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

/// Kleine Statusanzeige: live / nur REST / getrennt.
struct ConnectionBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Label(app.connection.title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(color)
            // Reiner Text in der Glas-Pille der Werkzeugleiste bekommt vom System keinen Innenabstand.
            .padding(.horizontal, 8)
            .accessibilityLabel("Verbindung: \(app.connection.title)")
    }

    private var symbol: String {
        switch app.connection {
        case .live: "dot.radiowaves.left.and.right"
        case .restOnly: "network"
        case .disconnected: "wifi.slash"
        }
    }

    private var color: Color {
        switch app.connection {
        case .live: .green
        case .restOnly: .orange
        case .disconnected: .red
        }
    }
}

#Preview {
    ContentView()
        .environment(AppState(client: MockDeviceClient(autoDosingDemo: true)))
}

/// Zeigt den Willkommensbildschirm vollflächig (iPhone/iPad) bzw. als Fenster-Blatt (Mac).
private struct WelcomeCover: ViewModifier {
    @Binding var isPresented: Bool
    let onFinish: (Bool) -> Void

    func body(content: Content) -> some View {
        #if os(macOS)
        content.sheet(isPresented: $isPresented) {
            WelcomeView(onFinish: onFinish).frame(minWidth: 420, minHeight: 640)
        }
        #else
        content.fullScreenCover(isPresented: $isPresented) { WelcomeView(onFinish: onFinish) }
        #endif
    }
}
