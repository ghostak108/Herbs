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

/// Geführte Einrichtung beim ersten Start (N3) im gemeinsamen Rahmen `WizardPage`. Die Bühne vom Start zeigt den Stand: graue Pflanze
/// mit Suchwellen, beim Fund richtet sie sich auf und wird grün. Schritte: Gerät finden, PIN (nur wenn nötig), Name, Kräuter, Fertig.
/// Echtes Gerät: nutzt den `ConnectionManager`. Simuliertes Gerät (Mock): simulierter Fund mit Debug-Schaltern.
struct SetupView: View {
    /// Mit dem Ort des Fingers auf „Los geht’s“, wenn die Einrichtung bis zum Ende durchlief; `nil` bei „Später“.
    let onFinish: (_ touch: CGPoint?) -> Void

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
    @State private var touch = CGPoint.zero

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
        WizardShell(title: "Einrichtung", closeTitle: "Später", close: { searchTask?.cancel(); onFinish(nil) }) {
            WizardPage(title: "Einrichtung", step: stepNumber, count: stepCount, page: cardKey, problem: pairProblem, compactStage: needsRoom,
                       primary: primary, secondary: secondary, touch: $touch) { top in
                SetupStage(mood: mood, searching: step == .device && phase == .searching, topInset: top)
            } content: {
                // Übereinander statt untereinander: Beim Wechsel schiebt der gehende Text den kommenden nicht nach unten.
                ZStack(alignment: .topLeading) { card }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: cardKey)
            }
            .keyboardDoneButton()
            .environment(\.hasKeyboardRow, true)
            .haptic(on: step) { _, new in new == .summary ? .success : .selection }
            .feedbackOverlay(nameModel?.feedback.flatMap { $0.kind == .failure ? $0 : nil }, dismiss: { nameModel?.dismissFeedback() }) {
                FeedbackBanner(feedback: $0) { nameModel?.dismissFeedback() }
            }
            #if DEBUG && os(iOS)
            .toolbar { ToolbarItem(placement: .primaryAction) { debugMenu } }
            #endif
        }
        #if DEBUG && os(macOS)
        .overlay(alignment: .topTrailing) { debugMenu.menuStyle(.borderlessButton).fixedSize().padding(16) }
        #endif
        .tint(HydroColors.brand)
        .onAppear(perform: restart)
        .onDisappear { searchTask?.cancel() }
        .onChange(of: phase) { _, new in if new != .searching { firstSearchDone = true } }
        .onChange(of: step) { _, new in
            if new == .name && nameModel == nil { nameModel = SettingsModel(app: app) }
        }
        .onChange(of: app.settings?.settingsRev) { _, _ in nameModel?.syncFromApp() }
    }

    private struct CardKey: Equatable { var step: SetupStep; var phase: SetupSearchPhase; var paired: Bool }
    private var cardKey: CardKey { CardKey(step: step, phase: phase, paired: isPaired) }

    private var pairProblem: String? { step == .pairing && !isPaired ? (isSimulated ? simPairError : link?.pairError) : nil }

    private var mood: HomeLevel {
        guard step == .device else { return .good }
        return switch phase {
        case .searching: .unknown
        case .choose, .found: .good
        case .notFound, .denied: .notice
        }
    }

    /// Prüfliste, Geräteauswahl und Zusammenfassung brauchen Platz, dort ist die Bühne kleiner.
    private var needsRoom: Bool {
        guard step == .device else { return step == .summary }
        return switch phase {
        case .choose, .notFound: true
        case .searching: slow
        case .found, .denied: false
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

    // MARK: Schritte

    private var swap: AnyTransition { .swap(reduceMotion: reduceMotion) }

    @ViewBuilder private var card: some View {
        switch step {
        case .device: deviceCard
        case .pairing: pairingCard
        case .name: nameCard.transition(swap)
        case .herbs: WizardStep(title: "Gemacht für \(SetupRules.herbsKind)", text: SetupRules.herbsText).transition(swap)
        case .summary: summaryCard.transition(swap)
        }
    }

    @ViewBuilder private var deviceCard: some View {
        switch phase {
        case .searching:
            WizardStep(title: "Suche dein Herbs …", text: firstSearchDone ? "Einen Moment, ich schaue im Netzwerk nach." : SetupRules.askText) {
                if slow { Text("Das dauert länger als sonst. Prüfe:").font(.callout).foregroundStyle(HydroColors.inkSecondary); SetupHints() }
            }
            .transition(swap)
        case .choose(let devices):
            WizardStep(title: "Mehrere Herbs gefunden", text: "Tippe auf deins.") {
                ForEach(devices) { device in
                    Button { link?.select(device) } label: { HerbsCard(ornament: false) { deviceRow(device) } }.buttonStyle(.plain)
                }
            }
            .transition(swap)
        case .found(let device):
            WizardStep(title: "\(device.info.deviceName) gefunden",
                       text: isSimulated ? "Simuliertes Gerät (nur Entwicklung)." : "Es ist im WLAN und antwortet.") {
                // Adresse und Firmware helfen sonst nur bei mehreren Geräten.
                if appMode == .developer { HerbsCard(ornament: false) { deviceRow(device) } }
            }
            .transition(swap)
        case .notFound(let message):
            WizardStep(title: "Kein Herbs gefunden") {
                if let message { Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(HydroColors.sunText) }
                SetupHints()
                manualBlock
            }
            .transition(swap)
        case .denied:
            WizardStep(title: "Netzwerkzugriff gesperrt", text: LocalNetworkRules.deniedText).transition(swap)
        }
    }

    private func deviceRow(_ device: FoundDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.fill").foregroundStyle(HydroColors.brand).accessibilityHidden(true)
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

    private var manualBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Oder trage die Adresse von Hand ein:").font(.callout).foregroundStyle(HydroColors.inkSecondary)
            TextField("z. B. 192.168.1.42 oder hydro.local", text: $manualHost)
                .accessibilityLabel("IP-Adresse oder Name")
                .herbsField(fill: HydroColors.card).autocorrectionDisabled()
                .onSubmit(connectManually)
                #if os(iOS)
                .textInputAutocapitalization(.never).keyboardType(.URL)
                #endif
            Button("Mit dieser Adresse suchen", action: connectManually)
                .buttonStyle(PillButtonStyle(kind: .secondary, compact: true)).disabled(DeviceEndpoint.parse(manualHost) == nil)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)     // wie die festen Knöpfe unten, sonst abgeschnitten
        }
    }

    @ViewBuilder private var pairingCard: some View {
        if isPaired {
            WizardStep(title: "Gekoppelt", text: "Diese App ist mit \(chosen?.info.deviceName ?? "deinem Herbs") gekoppelt.").transition(swap)
        } else {
            WizardStep(title: "PIN eingeben", text: SetupRules.pinText) {
                SecureField("PIN", text: $pin)
                    .herbsField(fill: HydroColors.card).onSubmit(pair)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                if let error = pairProblem {
                    Text(error).font(.callout).foregroundStyle(HydroColors.alert).fixedSize(horizontal: false, vertical: true)
                }
            }
            .transition(swap)
        }
    }

    @ViewBuilder private var nameCard: some View {
        let loaded = nameModel?.draft != nil
        WizardStep(title: "Wie soll dein Herbs heißen?",
                   text: loaded ? "Der Name erscheint in der App."
                       : "Die Einstellungen deines Herbs sind noch nicht geladen. Den Namen kannst du später in den Einstellungen ändern.") {
            if loaded {
                TextField("Name", text: Binding(get: { nameModel?.draft?.deviceName ?? "" },
                                                set: { nameModel?.draft?.deviceName = $0; nameFailed = false }))
                    .accessibilityLabel("Name deines Herbs")
                    .herbsField(fill: HydroColors.card)
            }
        }
    }

    private var summaryCard: some View {
        WizardStep(title: "Alles bereit", text: "Diese Einrichtung findest du später in den Einstellungen wieder.") {
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 12) {
                    summaryRow("Gerät", chosen.map { "\($0.endpoint.display)\(isSimulated ? " (simuliert)" : "")" } ?? "–")
                    summaryRow("Name", nameModel?.base?.deviceName ?? chosen?.info.deviceName ?? "–")
                    summaryRow("Pflanzen", SetupRules.herbsKind)
                }
            }
        }
    }

    private func summaryRow(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).foregroundStyle(HydroColors.ink) }
            .font(.body).foregroundStyle(HydroColors.inkSecondary)
    }

    // MARK: Knöpfe

    private var primary: WizardButton {
        switch step {
        case .device:
            switch phase {
            case .searching: WizardButton(title: "Suche läuft …", enabled: false) {}
            case .choose: WizardButton(title: "Gerät wählen", enabled: false) {}
            case .found: WizardButton(title: "Weiter", action: leaveDevice)
            case .notFound: WizardButton(title: "Neu suchen", symbol: "arrow.clockwise", action: restart)
            case .denied: WizardButton(title: "Einstellungen öffnen", symbol: "gearshape", action: openURL.systemSettings)
            }
        case .pairing:
            if isPaired { WizardButton(title: "Weiter") { go(.next) } }
            else {
                WizardButton(title: link?.isPairing == true ? "Koppeln …" : "Koppeln", symbol: "lock.open",
                             enabled: SetupRules.cleanedPin(pin) != nil && link?.isPairing != true, action: pair)
            }
        case .name:
            if nameFailed { WizardButton(title: "Ohne Speichern weiter") { nameModel?.discard(); nameFailed = false; go(.next) } }
            else { WizardButton(title: "Weiter", enabled: !nameInvalid && nameModel?.isSaving != true, action: saveName) }
        case .herbs: WizardButton(title: "Weiter") { go(.next) }
        case .summary: WizardButton(title: "Los geht’s", symbol: "checkmark") { setupDone = true; Task { onFinish(touch) } }
        }
    }

    private var secondary: WizardButton? {
        guard step == .device else { return WizardButton(title: "Zurück", kind: .secondary) { go(.previous) } }
        return switch phase {
        case .found, .denied: WizardButton(title: "Neu suchen", kind: .secondary, action: restart)
        case .searching, .choose, .notFound: nil
        }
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
}

/// Prüfliste, wenn nichts gefunden wurde. Eigene View, damit die Symbolspalte mit der gedeckelten Schrift aus `WizardStep` wächst.
private struct SetupHints: View {
    @ScaledMetric(relativeTo: .callout) private var symbolWidth = 26.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SetupRules.notFoundHints, id: \.text) { hint in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: hint.symbol).frame(width: symbolWidth).accessibilityHidden(true)
                    Text(hint.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout).foregroundStyle(HydroColors.ink)
            }
        }
    }
}

/// Bühne der Einrichtung: dieselbe Pflanze wie auf Start, dazu die Suchwellen.
private struct SetupStage: View {
    let mood: HomeLevel
    let searching: Bool
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PlantHero(mood: mood, topInset: topInset, calm: true)
            .allowsHitTesting(false)
            .overlay {
                if searching { SearchPulse(topInset: topInset).transition(.opacity) }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: searching)
    }
}

/// Suchwellen um die Pflanze, aus der Uhrzeit berechnet: höchstens 30 Bilder je Sekunde, ruhen in Hintergrund und Stromsparmodus.
/// Bei „Bewegung reduzieren“ stehen die Ringe still.
private struct SearchPulse: View {
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paused = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || paused)) { context in
            let t = reduceMotion ? 0.35 : context.date.timeIntervalSinceReferenceDate / 3.6
            Canvas { ctx, size in
                let crown = PlantHero.crown(in: size, topInset: topInset)
                for i in 0..<3 {
                    let phase = (t + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let r = (50 + 90 * phase) * crown.scale
                    ctx.stroke(Path(ellipseIn: CGRect(x: crown.center.x - r, y: crown.center.y - r, width: 2 * r, height: 2 * r)),
                               with: .color(HydroColors.brand.opacity(0.6 * sin(.pi * phase))), lineWidth: 2.5)
                }
            }
        }
        .decorPause($paused)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
