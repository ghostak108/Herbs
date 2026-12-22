import SwiftUI

/// Was Schritt 1 gerade zeigt: aus `ConnectionManager.state` (echtes Gerät) oder aus der Simulation (Mock).
enum SetupSearchPhase: Equatable {
    case searching
    case choose([FoundDevice])
    case found(FoundDevice)
    /// Nichts gefunden; Text nur, wenn er mehr sagt als die Prüfliste (z. B. Fehler der manuellen Adresse).
    case notFound(String?)
    case denied
}

/// Geführte Einrichtung beim ersten Start (N3): Vollbild-Assistent wie der Dünger-Assistent (14b),
/// Fortschritt oben, eine Karte, Knöpfe fest unten. Schritte: Gerät finden, PIN (nur wenn nötig), Name, Kräuter, Fertig.
/// Echtes Gerät: nutzt den `ConnectionManager`. Simuliertes Gerät (Mock): simulierter Fund mit Debug-Schaltern.
struct SetupView: View {
    /// `true`, wenn die Einrichtung bis zum Ende durchlief; `false` bei „Später“.
    let onFinish: (_ completed: Bool) -> Void

    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(DeviceSource.storageKey) private var deviceSource = DeviceSource.preset
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage("manualHost") private var manualHost = ""
    @AppStorage(SetupRules.doneKey) private var setupDone = false
    #if DEBUG
    @AppStorage(SetupRules.debugNothingKey) private var debugNothing = false
    @AppStorage(SetupRules.debugPinKey) private var debugPin = false
    @AppStorage("debugLocalNetworkDenied") private var debugDenied = false
    #endif

    @State private var step: SetupStep = .device
    @State private var simPhase: SetupSearchPhase = .searching
    @State private var simPaired = false
    @State private var searchTask: Task<Void, Never>?
    @State private var started = false
    @State private var firstSearchDone = false
    @State private var slow = false
    /// Gemerkt beim Verlassen von Schritt 1: Die PIN-Seite gehört dann zum Ablauf (auch nach dem Koppeln).
    @State private var pairingLatch = false
    @State private var chosen: FoundDevice?
    @State private var pin = ""
    @State private var simPairError: String?
    @State private var nameModel: SettingsModel?
    @State private var nameFailed = false

    // MARK: Zustand

    private var isSimulated: Bool { deviceSource == .mock && ConnectionSettings.mockAllowed(appMode) }

    private var phase: SetupSearchPhase {
        if !started { return .searching }
        if isSimulated { return simPhase }
        guard let link else { return .notFound(nil) }
        switch link.state {
        case .mock, .notSetUp, .searching: return .searching
        case .choose(let devices): return .choose(devices)
        case .needsPairing(let device), .connected(let device): return .found(device)
        case .failed(let message): return .notFound(message == ConnectionManager.notFoundText ? nil : message)
        case .localNetworkDenied: return .denied
        }
    }

    private var foundDevice: FoundDevice? { if case .found(let device) = phase { device } else { nil } }

    /// Verlangt das gefundene Gerät noch eine PIN?
    private var pinNeededNow: Bool {
        guard let device = foundDevice else { return false }
        if isSimulated { return device.info.pairingRequired && !simPaired }
        if let link, case .needsPairing = link.state { return true }
        return false
    }

    private var isPaired: Bool {
        if isSimulated { return simPaired }
        if let link, case .connected = link.state { return true }
        return false
    }

    private var pairingInPlay: Bool { pairingLatch || pinNeededNow }
    private var stepCount: Int { SetupRules.count(pairingNeeded: pairingInPlay) }
    private var stepNumber: Int { SetupRules.number(of: step, pairingNeeded: pairingInPlay) }
    private var simNeedsPin: Bool {
        #if DEBUG
        debugPin
        #else
        false
        #endif
    }

    // MARK: Aufbau

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    progressHeader
                    card
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: step)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(HerbsColors.paper.ignoresSafeArea())
            // Knöpfe unten fest: Wechselt die Karte ihre Höhe, springt der Hauptknopf nicht weg.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    // Feste Leiste: bei größter Schrift nicht über die Hälfte des Bildschirms (die Karte scrollt, die Leiste nicht).
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
                    .background(HerbsColors.paper)
            }
            .keyboardDoneButton()
            .hapticOnChange(step)
            .sensoryFeedback(.success, trigger: step == .summary)
            .feedbackOverlay(nameModel?.feedback.flatMap { $0.kind == .failure ? $0 : nil }, dismiss: { nameModel?.dismissFeedback() }) {
                FeedbackBanner(feedback: $0) { nameModel?.dismissFeedback() }
            }
            .navigationTitle("Einrichtung")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Später") { searchTask?.cancel(); onFinish(false) } }
                #if DEBUG
                ToolbarItem(placement: .primaryAction) { debugMenu }
                #endif
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 640)
        #endif
        .tint(HydroColors.green)
        .onAppear(perform: restart)
        .onDisappear { searchTask?.cancel() }
        .onChange(of: phase) { _, new in if new != .searching { firstSearchDone = true } }
        .onChange(of: step) { _, new in
            if new == .name && nameModel == nil { nameModel = SettingsModel(app: app) }
        }
        .onChange(of: app.settings?.settingsRev) { _, _ in nameModel?.syncFromApp() }
    }

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Schritt \(stepNumber) von \(stepCount)")
                .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .contentTransition(.numericText())
            ProgressView(value: Double(stepNumber), total: Double(stepCount))
                .tint(HydroColors.green).accessibilityHidden(true)
        }
    }

    #if DEBUG
    private var debugMenu: some View {
        Menu {
            Toggle("Nichts gefunden", isOn: $debugNothing)
            Toggle("Lokales Netzwerk gesperrt", isOn: $debugDenied)
            Toggle("Gerät verlangt PIN (\(SetupRules.debugPin))", isOn: $debugPin)
        } label: { Image(systemName: "ladybug") }
        .onChange(of: debugNothing) { restart() }
        .onChange(of: debugDenied) { restart() }
        .onChange(of: debugPin) { restart() }
    }
    #endif

    // MARK: Karten

    @ViewBuilder private var card: some View {
        HerbsCard(ornament: false, accent: HydroColors.green) {
            VStack(alignment: .leading, spacing: 14) {
                switch step {
                case .device: deviceCard
                case .pairing: pairingCard
                case .name: nameCard
                case .herbs: herbsCard
                case .summary: summaryCard
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fadeInOnAppear()
    }

    private func title(_ text: String) -> some View {
        Text(text).herbsCardTitleStyle().foregroundStyle(HydroColors.ink).accessibilityAddTraits(.isHeader)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func icon(_ name: String, _ color: Color = HydroColors.green) -> some View {
        Image(systemName: name).font(.system(size: 36)).foregroundStyle(color).accessibilityHidden(true)
    }

    @ViewBuilder private var deviceCard: some View {
        switch phase {
        case .searching:
            SearchPulse().frame(maxWidth: .infinity)
            title("Suche dein Herbs …")
            if !firstSearchDone { paragraph(SetupRules.askText) }
            else { paragraph("Einen Moment, ich schaue im Netzwerk nach.") }
            if slow { Text("Das dauert länger als sonst. Prüfe:").font(.callout).foregroundStyle(HydroColors.inkSecondary); hints }
        case .choose(let devices):
            icon("rectangle.stack")
            title("Mehrere Herbs gefunden")
            paragraph("Welches soll es sein?")
            ForEach(devices) { device in
                Button { link?.select(device) } label: { deviceRow(device) }.buttonStyle(.plain)
            }
        case .found(let device):
            icon("checkmark.circle.fill")
            title("\(device.info.deviceName) gefunden")
            deviceRow(device)
            if isSimulated { Text("Simuliertes Gerät (nur Entwicklung).").font(.callout).foregroundStyle(HydroColors.inkSecondary) }
        case .notFound(let message):
            icon("magnifyingglass", .orange)
            title("Kein Herbs gefunden")
            if let message { Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
            hints
            manualBlock
        case .denied:
            icon("network.slash", .orange)
            title("Netzwerkzugriff gesperrt")
            paragraph(SetupRules.deniedText)
            manualBlock
        }
    }

    private func deviceRow(_ device: FoundDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.fill").foregroundStyle(HydroColors.green).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.info.deviceName).font(.headline).foregroundStyle(HydroColors.ink)
                Text(isSimulated ? device.endpoint.display : "\(device.endpoint.display) · Firmware \(device.info.firmwareVersion)")
                    .font(.callout).foregroundStyle(HydroColors.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SetupRules.notFoundHints, id: \.text) { hint in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: hint.symbol).frame(width: 26).accessibilityHidden(true)
                    Text(hint.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout).foregroundStyle(HydroColors.ink)
            }
        }
    }

    private var manualBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Oder trage die Adresse von Hand ein:").font(.callout).foregroundStyle(HydroColors.inkSecondary)
            TextField("z. B. 192.168.1.42 oder hydro.local", text: $manualHost)
                .setupField().autocorrectionDisabled()
                .onSubmit(connectManually)
                #if os(iOS)
                .textInputAutocapitalization(.never).keyboardType(.URL)
                #endif
            Button("Mit dieser Adresse suchen", action: connectManually)
                .buttonStyle(.bordered).disabled(DeviceEndpoint.parse(manualHost) == nil)
        }
    }

    private var pairingCard: some View {
        Group {
            if isPaired {
                icon("lock.open.fill")
                title("Gekoppelt")
                paragraph("Diese App ist mit \(chosen?.info.deviceName ?? "deinem Herbs") gekoppelt.")
            } else {
                icon("lock.fill")
                title("PIN eingeben")
                paragraph("Gib die PIN von deinem Herbs ein. Sie wird nur zum Koppeln gesendet und nicht gespeichert.")
                SecureField("PIN", text: $pin)
                    .setupField().onSubmit(pair)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                if let error = (isSimulated ? simPairError : link?.pairError) {
                    Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var nameCard: some View {
        Group {
            icon("pencil.line")
            title("Wie soll dein Herbs heißen?")
            if nameModel?.draft != nil {
                TextField("Name", text: Binding(get: { nameModel?.draft?.deviceName ?? "" },
                                                set: { nameModel?.draft?.deviceName = $0; nameFailed = false }))
                    .setupField()
                paragraph("Der Name erscheint in der App.")
            } else {
                paragraph("Die Einstellungen deines Herbs sind noch nicht geladen. Den Namen kannst du später in den Einstellungen ändern.")
            }
        }
    }

    private var herbsCard: some View {
        Group {
            icon("leaf.fill")
            title(SetupRules.herbsKind)
            paragraph(SetupRules.herbsText)
        }
    }

    private var summaryCard: some View {
        Group {
            icon("checkmark.seal.fill")
            title("Alles bereit")
            summaryRow("Gerät", chosen.map { "\($0.endpoint.display)\(isSimulated ? " (simuliert)" : "")" } ?? "–")
            summaryRow("Name", nameModel?.base?.deviceName ?? chosen?.info.deviceName ?? "–")
            summaryRow("Pflanzen", SetupRules.herbsKind)
            paragraph("Herbs ist eingerichtet. Du findest alles Weitere in den Einstellungen, auch diese Einrichtung zum Wiederholen.")
        }
    }

    private func summaryRow(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).foregroundStyle(HydroColors.ink) }
            .font(.body).foregroundStyle(HydroColors.inkSecondary)
    }

    // MARK: Knöpfe

    /// Zwei feste Plätze (Hauptknopf, Nebenknopf): Der Hauptknopf bleibt in jedem Schritt an derselben Stelle.
    private var actions: some View {
        VStack(spacing: 10) {
            switch step {
            case .device:
                switch phase {
                case .searching: primary("Suche läuft …", "magnifyingglass") {}.disabled(true); secondary(nil) {}
                case .choose: primary("Gerät wählen", "hand.tap") {}.disabled(true); secondary(nil) {}
                case .found: primary("Weiter", "arrow.right", leaveDevice); secondary("Neu suchen", restart)
                case .notFound: primary("Neu suchen", "arrow.clockwise", restart); secondary(nil) {}
                case .denied: primary("Einstellungen öffnen", "gearshape", openSystemSettings); secondary("Neu suchen", restart)
                }
            case .pairing:
                if isPaired { primary("Weiter", "arrow.right") { go(.next) } }
                else {
                    primary(link?.isPairing == true ? "Koppeln …" : "Koppeln", "lock.open", pair)
                        .disabled(SetupRules.cleanedPin(pin) == nil || link?.isPairing == true)
                }
                secondary("Zurück") { go(.previous) }
            case .name:
                if nameFailed { primary("Ohne Speichern weiter", "arrow.right") { nameModel?.discard(); nameFailed = false; go(.next) } }
                else { primary("Weiter", "arrow.right", saveName).disabled(nameInvalid || nameModel?.isSaving == true) }
                secondary("Zurück") { go(.previous) }
            case .herbs:
                primary("Weiter", "arrow.right") { go(.next) }; secondary("Zurück") { go(.previous) }
            case .summary:
                primary("Los geht’s", "checkmark.circle.fill") { setupDone = true; onFinish(true) }; secondary("Zurück") { go(.previous) }
            }
        }
    }

    private func primary(_ title: String, _ systemImage: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: systemImage).foregroundStyle(HydroColors.onAccent).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).controlSize(.large)
    }

    /// `nil` = Platz bleibt frei (unsichtbar, nicht bedienbar), damit nichts springt.
    private func secondary(_ title: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title ?? "Zurück").frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.large)
            .opacity(title == nil ? 0 : 1).disabled(title == nil).accessibilityHidden(title == nil)
    }

    // MARK: Ablauf

    private enum Direction { case next, previous }

    private func go(_ direction: Direction) {
        let target = direction == .next ? SetupRules.next(after: step, pairingNeeded: pairingInPlay)
                                        : SetupRules.previous(before: step, pairingNeeded: pairingInPlay)
        if let target { step = target }
    }

    private func leaveDevice() {
        guard let device = foundDevice else { return }
        chosen = device
        pairingLatch = pinNeededNow
        pin = ""
        go(.next)
    }

    private var nameInvalid: Bool {
        guard let draft = nameModel?.draft else { return false }
        return SetupRules.cleanedName(draft.deviceName) == nil
    }

    private func saveName() {
        guard let model = nameModel else { go(.next); return }
        Task {
            if let draft = model.draft, let clean = SetupRules.cleanedName(draft.deviceName) {
                model.draft?.deviceName = clean
                if model.hasChanges {
                    await model.save()
                    if model.feedback?.kind == .failure { nameFailed = true; return }
                }
            }
            go(.next)
        }
    }

    private func pair() {
        guard let entered = SetupRules.cleanedPin(pin) else { return }
        pin = ""
        if isSimulated {
            if entered == SetupRules.debugPin { simPaired = true; simPairError = nil } else { simPairError = "Die PIN stimmt nicht." }
        } else if let link {
            Task { await link.pair(pin: entered) }
        }
    }

    // MARK: Suche

    /// (Neu) suchen. Beim ersten Mal erst nach einer kurzen Pause, damit die Erklärung zum iOS-Dialog zuerst zu lesen ist.
    private func restart() {
        searchTask?.cancel()
        slow = false
        searchTask = Task {
            if !started { try? await Task.sleep(for: .seconds(SetupRules.explainDelay)) }
            guard !Task.isCancelled else { return }
            started = true
            if isSimulated {
                await simulate()
            } else {
                deviceSource = .device   // ab hier eingerichtet: Die Erklärung war zu lesen, die App darf suchen
                link?.sourceChanged()
            }
            try? await Task.sleep(for: .seconds(SetupRules.searchTimeout))
            if !Task.isCancelled { slow = true }
        }
    }

    private func simulate() async {
        simPhase = .searching
        simPaired = false
        try? await Task.sleep(for: .seconds(SetupRules.simulatedSearch))
        guard !Task.isCancelled else { return }
        #if DEBUG
        if debugDenied { simPhase = .denied; return }
        if debugNothing { simPhase = .notFound(nil); return }
        #endif
        simPhase = .found(simulatedDevice(host: DeviceEndpoint.defaultHost.host))
    }

    private func simulatedDevice(host: String) -> FoundDevice {
        let info = DeviceInfo(deviceId: "hydro-sim", deviceName: app.settings?.deviceName ?? "Herbs",
                              apiVersion: DeviceInfo.supportedApiVersion, firmwareVersion: "simuliert",
                              pairingRequired: simNeedsPin)
        return FoundDevice(endpoint: DeviceEndpoint(host: host), info: info)
    }

    private func connectManually() {
        guard let endpoint = DeviceEndpoint.parse(manualHost) else { return }
        slow = false
        if isSimulated {
            simPhase = .found(simulatedDevice(host: endpoint.display))
        } else {
            started = true
            deviceSource = .device
            link?.preferManualAddress()
            link?.connect()
        }
    }

    private func openSystemSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { openURL(url) }
        #endif
    }
}

private extension View {
    /// Eingabefeld in der Karte: Papierfläche statt schwarzem Systemfeld (im Dunkelmodus lesbar, ohne harten Kontrast).
    func setupField() -> some View {
        self.padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 44)
            .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundStyle(HydroColors.ink)
    }
}

/// Suchanimation: Wellen um das WLAN-Symbol. Die Wellen werden aus der Uhrzeit berechnet (kein `repeatForever`),
/// damit keine Animation in die Position der Karte hineinläuft. Bei „Bewegung reduzieren“ ein ruhiger Ring.
private struct SearchPulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate / 2.4
            ZStack {
                if reduceMotion {
                    Circle().stroke(HydroColors.green.opacity(0.35), lineWidth: 2)
                } else {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = (t + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        Circle().stroke(HydroColors.green, lineWidth: 2)
                            .scaleEffect(0.3 + 0.7 * phase).opacity(0.7 * (1 - phase))
                    }
                }
                Image(systemName: "wifi").font(.system(size: 34)).foregroundStyle(HydroColors.green)
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
            }
        }
        .frame(width: 120, height: 120)
        .accessibilityHidden(true)
    }
}
