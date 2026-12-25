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
                    .tabItem {
                        // Von selbst füllt iOS alle Symbole. Die Marke ist fast so dunkel wie die Schrift, also zeigt auch die Form die Auswahl.
                        Label(section.title, systemImage: section.systemImage)
                            .environment(\.symbolVariants, app.selection == section ? .fill : .none)
                    }
                    .badge(section == .messages ? unreadImportant : 0)
                    .tag(section)
            }
        }
        // Tab-Leiste im Herbs-Look: Papierfläche (hell/dunkel) statt Systemmaterial, Haptik beim Wechsel.
        .toolbarBackground(HerbsColors.paper, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        // Korrigiert `keepSelectionValid` nur einen ungültigen Bereich (App-Start, Moduswechsel), bleibt es still.
        .haptic(on: app.selection) { old, _ in AppSection.valid(old, for: appMode) == old ? .selection : nil }
        #endif
        }
        .tint(HydroColors.brand)
        .environment(readStore)
        .modifier(FirstRunCover(isPresented: Binding(get: { !welcomeSeen || app.showSetup },
                                                     set: { if !$0 { welcomeSeen = true; app.showSetup = false } }),
                                startInSetup: welcomeSeen))
        // Fällt der gewählte Bereich im neuen Modus weg (oder passt der Startwert nicht zum Modus), zum ersten.
        // Gilt für jeden Weg zu einem Bereich: Moduswechsel, Mitteilung, Knopf.
        .onChange(of: appMode) { _, _ in keepSelectionValid() }
        .onChange(of: app.selection) { _, _ in keepSelectionValid() }
        .onAppear { keepSelectionValid() }
    }

    private func keepSelectionValid() {
        let valid = AppSection.valid(app.selection, for: appMode)
        if valid != app.selection { app.selection = valid }
    }
}

private extension AppSection {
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

/// Navigationsrahmen mit Titel und Verbindungsanzeige für jeden Bereich.
private struct SectionContainer: View {
    let section: AppSection
    @Environment(AppState.self) private var app
    @Environment(MessageReadStore.self) private var readStore: MessageReadStore?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Dieselbe Bedingung wie für „Alles gelesen“ in `MessagesView`.
    private var isTight: Bool { section == .messages && app.hasAllEvents && (readStore?.unreadCount(app.recentEvents) ?? 0) > 0 }

    var body: some View {
        NavigationStack {
            section.destination
                .navigationTitle(section.title)
                .toolbar {
                    ToolbarItem(placement: .automatic) { ConnectionBadge(isTight: isTight, isLargeType: typeSize.isAccessibilitySize) }
                }
        }
        .fadeInOnAppear()
    }
}

/// Kleine Statusanzeige: live / nur REST / getrennt. Beim simulierten Gerät steht nie „live“, sondern „Simuliert“.
struct ConnectionBadge: View {
    /// Daneben steht „Alles gelesen“. Passt der Text dann nicht, nur das Symbol statt eines umbrochenen Worts (C63).
    /// Feste Regel statt `ViewThatFits`: Die Werkzeugleiste hielte sonst die Breite des Textes frei.
    var isTight = false
    var isLargeType = false
    private var iconOnly: Bool { isTight && (isLargeType || app.isSimulated && app.connection != .live) }

    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    /// Die App sucht noch: Das ist kein Fehler, also grau statt rot (C63).
    private var searching: Bool { app.connection == .disconnected && link?.state == .searching }
    private var word: String { searching ? "sucht …" : app.connection.word(for: appMode) }

    var body: some View {
        Group {
            if iconOnly { Image(systemName: symbol) } else { Label(title, systemImage: symbol).labelStyle(.titleAndIcon) }
        }
            .font(.caption)
            .foregroundStyle(color)
            // Reiner Text in der Glas-Pille der Werkzeugleiste bekommt vom System keinen Innenabstand.
            .padding(.horizontal, 8)
            // Ein einziges Element: sonst liest VoiceOver in der Werkzeugleiste Symbol und Text zusätzlich einzeln.
            .accessibilityRepresentation {
                Text(app.isSimulated ? "Simuliertes Gerät, keine echten Werte. Verbindung: \(word)"
                                     : "Verbindung: \(spoken)")
            }
    }

    /// „etwas langsamer“ passt nicht in die Leiste, gesprochen schon.
    private var spoken: String { app.connection == .restOnly && appMode == .standard ? "verbunden, etwas langsamer" : word }

    private var title: String {
        guard app.isSimulated else { return word }
        return app.connection == .live ? "Simuliert" : "Simuliert: \(word)"
    }

    private var symbol: String {
        switch app.connection {
        case .live where app.isSimulated: "wand.and.stars"
        case .live: "dot.radiowaves.left.and.right"
        case .restOnly: "network"
        case .faulty: "exclamationmark.triangle"
        case .disconnected: searching ? "magnifyingglass" : "wifi.slash"
        }
    }

    private var color: Color {
        switch app.connection {
        case .live where app.isSimulated: HydroColors.indigo
        case .live: HydroColors.green
        case .restOnly, .faulty: HydroColors.sunText
        case .disconnected: searching ? HydroColors.inkSecondary : HydroColors.alert
        }
    }
}

private extension ConnectionStatus {
    /// „live“ und „nur REST“ sind Fachwörter: Im Standardmodus zählt nur, ob es verbunden ist.
    func word(for mode: AppMode) -> String { mode == .standard && (self == .live || self == .restOnly) ? "verbunden" : title }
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
    /// Schema der App hinter der Abdeckung. `FirstRunView` braucht es, weil `preferredColorScheme(nil)` das Dunkel von Willkommen nicht zurücknimmt.
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if os(macOS)
        content.sheet(isPresented: $isPresented) {
            FirstRunView(startInSetup: startInSetup, scheme: scheme) { isPresented = false }.frame(minWidth: 420, minHeight: 640)
        }
        #else
        content.fullScreenCover(isPresented: $isPresented) { FirstRunView(startInSetup: startInSetup, scheme: scheme) { isPresented = false } }
        #endif
    }
}

/// Willkommen → Einrichtung in einer Abdeckung (zwei Abdeckungen nacheinander öffnen sich unzuverlässig).
private struct FirstRunView: View {
    let startInSetup: Bool
    let scheme: ColorScheme
    let close: () -> Void
    @State private var setup: Bool
    /// Willkommen liegt noch über der Einrichtung, bis das Loch darin alles freigegeben hat.
    @State private var welcomeVisible: Bool
    @State private var origin = CGPoint.zero
    @State private var hole: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(startInSetup: Bool, scheme: ColorScheme, close: @escaping () -> Void) {
        self.startInSetup = startInSetup
        self.scheme = scheme
        self.close = close
        _setup = State(initialValue: startInSetup)
        _welcomeVisible = State(initialValue: !startInSetup)
    }

    var body: some View {
        ZStack {
            if setup { SetupView { _ in close() } }
            if welcomeVisible {
                WelcomeView(onSetup: openSetup, onSkip: close)
                    .environment(\.colorScheme, .dark)      // sonst springt das Grün, sobald unten die Einrichtung ihr Schema bekommt
                    .mask { RevealHole(origin: origin, progress: hole).fill(style: FillStyle(eoFill: true)).ignoresSafeArea() }
                    .allowsHitTesting(!setup)
                    .accessibilityHidden(setup)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // Willkommen ist immer tiefgrün: Uhrzeit und Akku brauchen dort auch im hellen Modus helle Schrift.
        .preferredColorScheme(setup ? scheme : .dark)
    }

    /// Die Einrichtung liegt fertig unter Willkommen; vom Finger aus öffnet sich ein Kreis dorthin (C64).
    private func openSetup(from point: CGPoint) {
        guard !setup else { return }
        origin = point
        setup = true
        #if os(macOS)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) { welcomeVisible = false }
        #else
        guard !reduceMotion else { welcomeVisible = false; return }
        withAnimation(.easeInOut(duration: 0.65), completionCriteria: .removed) { hole = 1 } completion: { welcomeVisible = false }
        #endif
    }
}

/// Ganze Fläche mit rundem Loch um `origin`, mit der Even-odd-Regel zu füllen. `progress` 0 = kein Loch, 1 = alles frei.
nonisolated private struct RevealHole: Shape {
    let origin: CGPoint
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        guard progress > 0 else { return path }
        let radius = WelcomeRules.revealRadius(from: origin, in: rect.size) * progress
        path.addEllipse(in: CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2))
        return path
    }
}
