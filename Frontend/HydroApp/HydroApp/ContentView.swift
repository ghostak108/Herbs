import SwiftUI

/// Wurzelansicht: eine `TabView` für iPhone, iPad und Mac.
struct ContentView: View {
    @Environment(AppState.self) private var app
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(WelcomeRules.seenKey) private var welcomeSeen = false
    @State private var readStore = MessageReadStore(defaults: AppDefaults.store)
    @State private var rise = LaunchRise()
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = SetupReveal()
    @State private var sidebarOpen = false
    /// Die Seitenleiste des iPads schreibt die Auswahl weiß auf den Farbton, die obere Leiste nimmt ihn als Schriftfarbe.
    /// Die Marke ist im Dunkeln Sand: Für die Seitenleiste wäre das unlesbar.
    private var barTint: Color { sidebarOpen ? HerbsColors.sidebar : HydroColors.brand }
    #else
    private let barTint = HydroColors.brand
    #endif

    /// Ungelesene wichtige Meldungen fürs Badge am Tab (0 = kein Badge).
    private var unreadImportant: Int { readStore.unreadImportantCount(app.recentEvents) }

    var body: some View {
        @Bindable var app = app
        let sections = AppSection.sections(for: appMode)

        TabView(selection: $app.selection) {
            ForEach(sections) { section in
                Tab(value: section) {
                    SectionContainer(section: section)
                        #if os(iOS)
                        .modifier(SidebarWatch(open: $sidebarOpen))
                        #endif
                } label: {
                    // Von selbst füllt iOS alle Symbole. Die Marke ist fast so dunkel wie die Schrift, also zeigt auch die Form die Auswahl.
                    Label(section.title, systemImage: section.systemImage)
                        .environment(\.symbolVariants, app.selection == section ? .fill : .none)
                }
                .badge(section == .messages ? unreadImportant : 0)
            }
        }
        // iPhone: Leiste unten. iPad: oben oder als Seitenleiste. Mac: Seitenleiste. Jeder Bereich bleibt beim Wechsel bestehen,
        // damit ein ungesicherter Entwurf in den Einstellungen nicht verloren geht (C51).
        .tabViewStyle(.sidebarAdaptable)
        #if os(macOS)
        .background(SidebarWidth(minimum: 186))
        #else
        // Tab-Leiste im Herbs-Look: Papierfläche (hell/dunkel) statt Systemmaterial, Haptik beim Wechsel.
        .toolbarBackground(HerbsColors.paper, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        // Korrigiert `keepSelectionValid` nur einen ungültigen Bereich (App-Start, Moduswechsel), bleibt es still.
        .haptic(on: app.selection) { old, _ in AppSection.valid(old, for: appMode) == old && !reveal.isRunning ? .selection : nil }
        #endif
        .tint(barTint)
        .environment(readStore)
        .environment(rise)
        .environment(\.firstRunCovers, showsFirstRun)
        .modifier(FirstRunCover(isPresented: Binding(get: { showsFirstRun }, set: { if !$0 { endFirstRun() } }),
                                startInSetup: welcomeSeen, finish: finishSetup))
        #if os(iOS)
        .overlay { if reveal.isRunning { SetupRevealOverlay(reveal: reveal) } }
        .haptic(on: reveal.count) { _, _ in .touch }
        #endif
        .onChange(of: scenePhase) { _, phase in rise.scene(phase) }
        // Fällt der gewählte Bereich im neuen Modus weg (oder passt der Startwert nicht zum Modus), zum ersten.
        // Gilt für jeden Weg zu einem Bereich: Moduswechsel, Mitteilung, Knopf.
        .onChange(of: appMode) { _, _ in keepSelectionValid() }
        .onChange(of: app.selection) { _, _ in keepSelectionValid() }
        .onAppear { keepSelectionValid() }
    }

    private var showsFirstRun: Bool { !welcomeSeen || app.showSetup }
    private func endFirstRun() { welcomeSeen = true; app.showSetup = false }

    /// „Los geht’s“: zur Startseite, die Pflanze richtet sich dort auf. Auf iPhone und iPad öffnet sich dazu der Kreis vom Finger aus.
    private func finishSetup(from touch: CGPoint) {
        rise.begin()
        #if os(iOS)
        if !reduceMotion, reveal.open(from: touch, close: endFirstRun) { app.selection = .home; return }
        #endif
        app.selection = .home
        endFirstRun()
    }

    private func keepSelectionValid() {
        let valid = AppSection.valid(app.selection, for: appMode)
        if valid != app.selection { app.selection = valid }
    }
}

private extension AppSection {
    /// Seiten aus Karten mit `PageIntro` darüber. Die übrigen füllen die ganze Breite, dort passt der Titel der Leiste.
    var hasPageIntro: Bool {
        switch self {
        case .care, .simpleHistory, .messages, .control, .settings: true
        case .home, .dashboard, .history, .events: false
        }
    }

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

#if os(iOS)
/// Meldet, ob die Bereiche gerade als Seitenleiste stehen; das weiß nur der Inhalt eines Tabs.
private struct SidebarWatch: ViewModifier {
    @Binding var open: Bool
    @Environment(\.tabBarPlacement) private var placement

    func body(content: Content) -> some View {
        content.onChange(of: placement, initial: true) { _, new in open = new == .sidebar }
    }
}
#endif

/// Navigationsrahmen mit Titel und Verbindungsanzeige für jeden Bereich.
private struct SectionContainer: View {
    let section: AppSection
    @Environment(AppState.self) private var app
    @Environment(MessageReadStore.self) private var readStore: MessageReadStore?
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    private var isWide: Bool { width == .regular }
    private let badgePlacement = ToolbarItemPlacement.automatic
    #else
    private let isWide = true
    private let badgePlacement = ToolbarItemPlacement.primaryAction
    #endif

    /// Breite Kartenseite: Titel und Verbindungsanzeige stehen bündig über den Karten (`PageIntro`), nicht in der Leiste.
    private var titleInPage: Bool { isWide && section.hasPageIntro }

    /// In den Meldungen steht daneben „Alles gelesen“.
    private var isTight: Bool { section == .messages && readStore?.offersMarkAll(app) == true }

    var body: some View {
        NavigationStack {
            section.destination
                .navigationTitle(section.title)
                // Immer dieselben Modifier, nur ihre Werte wechseln: Ein `if` baute die Seite beim Ändern der Fenstergröße neu.
                .environment(\.pageTitle, titleInPage ? section.title : nil)
                .toolbar(removing: titleInPage ? .title : nil)
                #if os(iOS)
                .navigationBarTitleDisplayMode(titleInPage ? .inline : .automatic)
                #endif
                .toolbar {
                    #if os(macOS)
                    ToolbarSpacer(.flexible)     // ohne sichtbaren Titel rückten die Knöpfe sonst nach links
                    #endif
                    if !titleInPage {
                        ToolbarItem(placement: badgePlacement) { ConnectionBadge(isTight: isTight, isLargeType: typeSize.isAccessibilitySize) }
                    }
                }
        }
        .tint(HydroColors.brand)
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
            .font(.caption).lineLimit(1).fixedSize()     // sonst bricht „Simuliert“ auf dem iPad mini um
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
    let finish: (CGPoint) -> Void
    /// Schema der App hinter der Abdeckung. `FirstRunView` braucht es, weil `preferredColorScheme(nil)` das Dunkel von Willkommen nicht zurücknimmt.
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if os(macOS)
        content.sheet(isPresented: $isPresented) {
            FirstRunView(startInSetup: startInSetup, scheme: scheme, finish: finish) { isPresented = false }.frame(minWidth: 480, idealWidth: 540, minHeight: 640, idealHeight: 680)
        }
        #else
        content.fullScreenCover(isPresented: $isPresented) { FirstRunView(startInSetup: startInSetup, scheme: scheme, finish: finish) { isPresented = false } }
        #endif
    }
}

/// Willkommen → Einrichtung in einer Abdeckung (zwei Abdeckungen nacheinander öffnen sich unzuverlässig).
private struct FirstRunView: View {
    let startInSetup: Bool
    let scheme: ColorScheme
    let finish: (CGPoint) -> Void
    let close: () -> Void
    @State private var setup: Bool
    /// Willkommen liegt noch über der Einrichtung, bis das Loch darin alles freigegeben hat.
    @State private var welcomeVisible: Bool
    @State private var origin = CGPoint.zero
    @State private var hole: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(startInSetup: Bool, scheme: ColorScheme, finish: @escaping (CGPoint) -> Void, close: @escaping () -> Void) {
        self.startInSetup = startInSetup
        self.scheme = scheme
        self.finish = finish
        self.close = close
        _setup = State(initialValue: startInSetup)
        _welcomeVisible = State(initialValue: !startInSetup)
    }

    var body: some View {
        ZStack {
            if setup { SetupView { touch in if let touch { finish(touch) } else { close() } } }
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

#if os(macOS)
/// Mindestbreite der Seitenleiste. Das System rechnet mit normaler Schrift, die Auswahl ist aber fett: „Einstellungen“ wurde gekürzt (C51).
/// Für die Leiste einer `TabView` bietet SwiftUI keine Breite an. Findet sich die Leiste nicht, bleibt alles, wie es ist.
private struct SidebarWidth: NSViewRepresentable {
    let minimum: CGFloat

    func makeNSView(context: Context) -> NSView { Probe(minimum: minimum) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        let minimum: CGFloat
        init(minimum: CGFloat) { self.minimum = minimum; super.init(frame: .zero) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Die Leiste entsteht kurz nach dem Fenster, und SwiftUI setzt ihre Mindestbreite bei Wechseln zurück: danach jeweils neu setzen.
            watch = Task { [weak self] in
                for _ in 0..<20 {
                    if let split = self?.window?.contentView.flatMap(Self.split(in:)) {
                        self?.widen(split)
                        for await _ in NotificationCenter.default.notifications(named: NSSplitView.didResizeSubviewsNotification, object: split).map({ _ in () }) {
                            self?.widen(split)
                        }
                        return
                    }
                    try? await Task.sleep(for: .seconds(0.1))
                    if Task.isCancelled { return }
                }
            }
        }

        private var watch: Task<Void, Never>? { didSet { oldValue?.cancel() } }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if window == nil { watch = nil }
        }

        private func widen(_ split: NSSplitView) {
            guard let item = (split.delegate as? NSSplitViewController)?.splitViewItems.first, item.behavior == .sidebar,
                  item.minimumThickness < minimum else { return }
            item.minimumThickness = minimum
        }

        private static func split(in view: NSView) -> NSSplitView? {
            if let split = view as? NSSplitView { return split }
            for child in view.subviews { if let found = split(in: child) { return found } }
            return nil
        }
    }
}
#endif
