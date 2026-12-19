import SwiftUI

/// Wie die App das Gerät findet (`ConnectionManager`, Phase 7).
enum ConnectionMode: String, CaseIterable, Identifiable {
    case automatic, manual

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Automatisch (Bonjour)"
        case .manual: "Manuelle Adresse"
        }
    }
}

/// Einstellungen: Geräteeinstellungen (werden per `PUT /settings` ins Gerät geschrieben) und lokale
/// Einstellungen (nur diese App, `@AppStorage`). Alles Geräteseitige wird erst mit „Sichern“ übertragen.
struct SettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        SettingsContent(app: app)
    }
}

private struct SettingsContent: View {
    @Environment(AppState.self) private var app
    @State private var model: SettingsModel
    @State private var showCalibration = false

    @AppStorage("levelDisplayMode") private var levelMode: LevelDisplayMode = .switchOnly
    @AppStorage("connectionMode") private var connectionMode: ConnectionMode = .automatic
    @AppStorage("manualHost") private var manualHost = ""
    @AppStorage("deviceSource") private var deviceSource: DeviceSource = .mock
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(AppMode.noticeShownKey) private var developerNoticeShown = false
    @AppStorage(WelcomeRules.seenKey) private var welcomeSeen = true
    @State private var showDeveloperNotice = false
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    /// Nur im Speicher, wird nach jedem Kopplungsversuch geleert und nie gespeichert.
    @State private var pin = ""

    /// Reihenfolge wie im Dashboard.
    private let metricOrder: [Metric] = [.waterTempC, .ecMsCm, .ph, .levelPct, .airTempC, .airHumidityPct, .lux]

    init(app: AppState) {
        _model = State(initialValue: SettingsModel(app: app))
    }

    var body: some View {
        Group {
            if let settings = model.draft {
                form(settings)
            } else {
                // Ohne Gerätedaten (erste Kopplung, Gerät nicht erreichbar) muss die Verbindung trotzdem
                // einstellbar bleiben: PIN eingeben, Adresse ändern oder zurück zum simulierten Gerät wechseln.
                Form {
                    Section {
                        Label("Sobald das Gerät antwortet, erscheinen hier die Geräteeinstellungen.", systemImage: "gearshape")
                            .foregroundStyle(.secondary)
                    }
                    connectionSection
                    modeSection
                }
                .herbsForm()
                #if os(macOS)
                .formStyle(.grouped)
                #endif
                .keyboardDoneButton()
            }
        }
        .navigationTitle("Einstellungen")
        .onAppear { normalizeSource() }
        .onChange(of: appMode) { _, _ in normalizeSource() }
        .onChange(of: app.settings) { _, _ in model.syncFromApp() }
        .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { FeedbackBanner(feedback: $0) { model.dismissFeedback() } }
        .sheet(isPresented: $showCalibration) {
            CalibrationView(app: app)
        }
    }

    // MARK: Modus

    /// Schalter für den Entwicklermodus. Beim ersten Einschalten kommt einmalig ein Hinweis.
    @ViewBuilder
    private var modeSection: some View {
        Section {
            HerbsToggleRow(isOn: Binding(
                get: { appMode == .developer },
                set: { on in
                    if on && !developerNoticeShown { showDeveloperNotice = true } else { appMode = on ? .developer : .standard }
                })) { Text("Entwicklermodus") }
            Button("Einführung ansehen") { welcomeSeen = false }
            if appMode == .developer {
                NavigationLink("Designvorschau") { DesignGallery() }
            }
        } header: {
            HerbsSectionTitle("Ansicht")
        } footer: {
            Text("Für Technikfreunde: zeigt zusätzliche Daten und Funktionen. Die Sicherheitsgrenzen des Geräts bleiben unverändert. Gespeichert nur auf diesem Gerät.")
        }
        .alert("Entwicklermodus einschalten?", isPresented: $showDeveloperNotice) {
            Button("Einschalten") {
                developerNoticeShown = true
                appMode = .developer
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Für Technikfreunde: Falsche Werte können die Pflanzen schädigen.")
        }
    }

    // MARK: Formular

    private func form(_ s: DeviceSettings) -> some View {
        Form {
            statusSection
            // Alltag zuerst: Verbindung, Ansicht, Gerät. Danach die Technik.
            connectionSection
            modeSection
            if appMode == .developer { displaySection }
            deviceSection(s)
            thresholdSection(s)
            // Regelwerte und freie Zeitpläne gehören zum Entwicklermodus (Standard = Herbs-Werksbetrieb).
            if appMode == .developer {
                dosingSection(s)
                circulationScheduleSection(s)
                dosingScheduleSection(s)
            }
        }
        .herbsForm()
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .keyboardDoneButton()
        // Unten statt als Abschnitt oben: Ein Abschnitt über den Reglern würde beim ersten Antippen von − oder +
        // alles nach unten schieben (Sprung). Die Leiste unten verändert die Scrollposition nicht.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.hasChanges && model.conflict == nil { changesBar }
        }
        .animation(.smooth(duration: 0.3), value: model.hasChanges)
    }

    private var changesBar: some View {
        HStack(spacing: 12) {
            Label("\(model.changes.count) ungesichert", systemImage: "pencil.circle")
                .font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button("Verwerfen", role: .destructive) { model.discard() }
                .buttonStyle(.bordered).disabled(model.isSaving)
            Button("Sichern") { Task { await model.save() } }
                .buttonStyle(.borderedProminent).disabled(!model.canSave)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Bindung auf ein Feld des Entwurfs.
    private func field<T>(_ keyPath: WritableKeyPath<DeviceSettings, T>, fallback: T) -> Binding<T> {
        Binding(get: { model.draft?[keyPath: keyPath] ?? fallback },
                set: { model.draft?[keyPath: keyPath] = $0 })
    }

    // MARK: Meldungen

    @ViewBuilder
    private var statusSection: some View {
        let showsAnything = model.conflict != nil || !model.issues.isEmpty
            || model.deviceChangedMeanwhile || app.settingsFromCache
        if showsAnything {
            Section {
                if let conflict = model.conflict { conflictView(conflict) }
                if app.settingsFromCache {
                    Label("Gespeicherter Stand aus dem Zwischenspeicher. Das Gerät hat ihn noch nicht bestätigt.", systemImage: "externaldrive")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if model.deviceChangedMeanwhile && model.conflict == nil {
                    Label("Das Gerät hat die Einstellungen geändert. Beim Sichern werden beide Stände abgeglichen.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.callout).foregroundStyle(.orange)
                }
                ForEach(model.issues) { issue in
                    Label(issue.text, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.red)
                }
            }
        }
    }

    private func conflictView(_ conflict: SettingsConflict) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Einstellungen am Gerät zwischenzeitlich geändert", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.headline).foregroundStyle(.orange)
            Text("Dein Stand beruhte auf einer älteren Revision. Gesichert wurde nichts. Deine Änderungen: \(conflict.summary).")
                .font(.callout)
            Button("Meine Änderungen erneut anwenden") { model.reapplyMyChanges() }
                .buttonStyle(.borderedProminent)
            Button("Gerätestand übernehmen (Änderungen verwerfen)", role: .destructive) { model.takeDeviceVersion() }
                .buttonStyle(.bordered)
        }
    }

    // MARK: Gerät

    private func deviceSection(_ s: DeviceSettings) -> some View {
        Section {
            TextField("Gerätename", text: field(\.deviceName, fallback: s.deviceName))
                .autocorrectionDisabled()
            if appMode == .developer {
                LabeledContent("Zeitzone", value: s.timezone)
                LabeledContent("Aufzeichnung", value: "alle \(s.logging.intervalS) s")
                if let info = app.deviceInfo {
                    LabeledContent("Gerätekennung", value: info.deviceId)
                    LabeledContent("Firmware", value: info.firmwareVersion)
                }
            }
        } header: {
            HerbsSectionTitle(appMode == .developer ? "Gerät" : "Name deines Herbs")
        } footer: {
            if appMode == .developer {
                Text("Zeitzone und Aufzeichnungsintervall ändert nur das Gerät selbst. WLAN-Zugang und PIN lassen sich nicht über die App ändern.")
            }
        }
    }

    // MARK: Grenzwerte

    private func thresholdSection(_ s: DeviceSettings) -> some View {
        Section {
            ForEach(metricOrder) { metric in
                let threshold = Binding(
                    get: { model.draft?.thresholds[metric] ?? Threshold() },
                    set: { model.draft?.thresholds[metric] = $0 })
                let notInstalled = app.state?.sensorStatus[metric] == .notInstalled
                if appMode == .developer {
                    ThresholdRow(metric: metric, threshold: threshold, notInstalled: notInstalled)
                } else {
                    ThresholdSliderRow(metric: metric, threshold: threshold, notInstalled: notInstalled)
                }
            }
        } header: {
            HerbsSectionTitle(appMode == .developer ? "Grenzwerte und Alarme" : "Benachrichtigen, wenn …")
        } footer: {
            Text(appMode == .developer
                 ? "Leer lassen = keine Grenze. Über- oder Unterschreitung löst im Gerät einen Alarm aus; das Dashboard färbt die Kachel danach."
                 : "Schalter aus = keine Grenze. Wird eine Grenze über- oder unterschritten, löst das Gerät einen Alarm aus.")
        }
    }

    // MARK: Dosierung

    private func dosingSection(_ s: DeviceSettings) -> some View {
        let hard = s.hardLimits
        let steps = app.settings?.dosing.stepsPerMl ?? s.dosing.stepsPerMl
        return Section {
            Stepper(value: field(\.dosing.maxSingleMl, fallback: s.dosing.maxSingleMl), in: 0.1...hard.maxSingleMl, step: 0.1) {
                StepperLabel(title: "Höchstmenge je Dosierung", value: "\(SettingsRules.number(model.draft?.dosing.maxSingleMl ?? 0)) ml")
            }
            Stepper(value: field(\.dosing.maxPerHourMl, fallback: s.dosing.maxPerHourMl), in: 0.1...hard.maxPerHourMl, step: 0.5) {
                StepperLabel(title: "Höchstmenge je Stunde", value: "\(SettingsRules.number(model.draft?.dosing.maxPerHourMl ?? 0)) ml")
            }
            Stepper(value: field(\.dosing.minIntervalS, fallback: s.dosing.minIntervalS), in: 0...86_400, step: 10) {
                StepperLabel(title: "Mindestabstand", value: "\(model.draft?.dosing.minIntervalS ?? 0) s")
            }
            HerbsToggleRow(isOn: field(\.dosing.requireCirculation, fallback: s.dosing.requireCirculation)) { Text("Nur bei laufender Tauchpumpe dosieren") }
            LabeledContent("Kalibrierung", value: steps > 0 ? "\(SettingsRules.number(steps)) Schritte/ml" : "nicht kalibriert")
            Button { showCalibration = true } label: {
                Label(steps > 0 ? "Dosierpumpe neu kalibrieren …" : "Dosierpumpe kalibrieren …", systemImage: "scalemass")
            }
        } header: {
            HerbsSectionTitle("Dosierung")
        } footer: {
            Text("Die Hardgrenzen sind fest im Gerät: höchstens \(SettingsRules.number(hard.maxSingleMl)) ml je Dosierung und \(SettingsRules.number(hard.maxPerHourMl)) ml je Stunde. Die Kalibrierung wird sofort ins Gerät geschrieben, alles andere erst mit „Sichern“.")
        }
    }

    // MARK: Zeitpläne

    private func circulationScheduleSection(_ s: DeviceSettings) -> some View {
        Section {
            ForEach(field(\.schedules.circulation, fallback: s.schedules.circulation)) { $row in
                NavigationLink {
                    CirculationScheduleForm(schedule: $row)
                } label: {
                    ScheduleRowLabel(title: "\(row.startLocal) bis \(row.endLocal)", detail: SettingsRules.daysSummary(row.days), enabled: row.enabled)
                }
            }
            .onDelete { model.draft?.schedules.circulation.remove(atOffsets: $0) }
            Button {
                if let list = model.draft?.schedules.circulation {
                    model.draft?.schedules.circulation.append(SettingsRules.newCirculationSchedule(existing: list))
                }
            } label: { Label("Zeitfenster hinzufügen", systemImage: "plus") }
            .disabled((model.draft?.schedules.circulation.count ?? 0) >= SettingsRules.maxScheduleRows)
        } header: {
            HerbsSectionTitle("Zeitplan Tauchpumpe")
        } footer: {
            Text("Zeiten gelten in der Zeitzone des Geräts (\(s.timezone)). Die Zeitpläne laufen im Gerät, auch wenn die App aus ist. Höchstens \(SettingsRules.maxScheduleRows) Zeilen.")
        }
    }

    private func dosingScheduleSection(_ s: DeviceSettings) -> some View {
        let maxVolume = min(model.draft?.dosing.maxSingleMl ?? s.dosing.maxSingleMl, s.hardLimits.maxSingleMl)
        return Section {
            ForEach(field(\.schedules.dosing, fallback: s.schedules.dosing)) { $row in
                NavigationLink {
                    DosingScheduleForm(schedule: $row, maxVolumeMl: maxVolume)
                } label: {
                    ScheduleRowLabel(title: "\(row.timeLocal) · \(SettingsRules.number(row.volumeMl)) ml", detail: SettingsRules.daysSummary(row.days), enabled: row.enabled)
                }
            }
            .onDelete { model.draft?.schedules.dosing.remove(atOffsets: $0) }
            Button {
                if let list = model.draft?.schedules.dosing {
                    let volume = min(1, maxVolume)
                    model.draft?.schedules.dosing.append(SettingsRules.newDosingSchedule(existing: list, volumeMl: volume))
                }
            } label: { Label("Dosierung hinzufügen", systemImage: "plus") }
            .disabled((model.draft?.schedules.dosing.count ?? 0) >= SettingsRules.maxScheduleRows)
        } header: {
            HerbsSectionTitle("Zeitplan Dosierung")
        } footer: {
            Text("Zeitplan-Dosierungen unterliegen denselben Prüfungen wie manuelle (Mengen, Stundenlimit, Abstand). Wird eine abgelehnt, meldet das Gerät einen Alarm.")
        }
    }

    // MARK: Lokal

    private var displaySection: some View {
        Section {
            Picker("Füllstand anzeigen als", selection: $levelMode) {
                ForEach(LevelDisplayMode.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            HerbsSectionTitle("Anzeige (nur diese App)")
        } footer: {
            Text("Temperaturen werden immer in °C angezeigt, weil das Gerät in °C misst. „OK / Niedrig“ passt, falls der Füllstand nur ein Schaltsensor ist.")
        }
    }

    private var connectionSection: some View {
        Section {
            if mockAllowed {
                Picker("Quelle", selection: $deviceSource) {
                    ForEach(DeviceSource.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: deviceSource) { link?.sourceChanged() }
            }

            if deviceSource == .device {
                Picker("Gerät finden", selection: $connectionMode) {
                    ForEach(ConnectionMode.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: connectionMode) { link?.connect() }
                if connectionMode == .manual {
                    TextField("IP-Adresse oder Name, z. B. 192.168.1.42", text: $manualHost)
                        .autocorrectionDisabled()
                        .onSubmit { link?.connect() }
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                }
                linkStatus
            }
            Label("Herbs funkt nur im 2,4-GHz-WLAN. Telefon oder Mac müssen im selben Netz sein.", systemImage: "wifi")
                .font(.callout).foregroundStyle(.secondary)
        } header: {
            HerbsSectionTitle("Dein Herbs-Gerät")
        } footer: {
            Text(deviceSource == .mock
                 ? "Die App läuft gegen ein simuliertes Gerät. „Echtes Gerät“ sucht den ESP32 im lokalen Netz."
                 : "Der Zugang zu deinem Herbs liegt im Schlüsselbund. Die PIN wird nur zum Koppeln gesendet und nicht gespeichert.")
        }
    }

    @ViewBuilder
    private var linkStatus: some View {
        if let link {
            switch link.state {
            case .mock:
                EmptyView()
            case .searching:
                HStack { ProgressView().controlSize(.small); Text("Suche das Gerät …") }
            case .choose(let devices):
                Text("Mehrere Geräte gefunden. Welches soll es sein?").font(.callout)
                ForEach(devices) { device in
                    Button("\(device.info.deviceName) (\(device.endpoint.display))") { link.select(device) }
                }
            case .needsPairing(let device):
                Label("\(device.info.deviceName) gefunden. Zum Koppeln die PIN vom Gerät eingeben.", systemImage: "lock")
                    .font(.callout)
                SecureField("PIN", text: $pin)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .onSubmit { startPairing(link) }
                Button(link.isPairing ? "Koppeln …" : "Koppeln") { startPairing(link) }
                    .disabled(link.isPairing || pin.isEmpty)
                if let error = link.pairError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            case .connected(let device):
                Label("Verbunden mit \(device.info.deviceName) (Firmware \(device.info.firmwareVersion), \(device.endpoint.display))",
                      systemImage: "checkmark.circle")
                    .font(.callout)
                Button("Neu suchen") { link.connect() }
                if device.info.pairingRequired {
                    Button("Kopplung lösen", role: .destructive) { Task { await link.unpair() } }
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
                Button("Erneut versuchen") { link.connect() }
            }
        }
    }

    /// Simuliertes Gerät nur im Entwicklermodus oder in Debug-Builds. Sonst zurück auf das echte Gerät.
    private var mockAllowed: Bool {
        #if DEBUG
        true
        #else
        appMode == .developer
        #endif
    }

    private func normalizeSource() {
        guard !mockAllowed, deviceSource == .mock else { return }
        deviceSource = .device
        link?.sourceChanged()
    }

    private func startPairing(_ link: ConnectionManager) {
        let entered = pin
        pin = ""
        Task { await link.pair(pin: entered) }
    }
}

// MARK: - Bausteine

private struct ScheduleRowLabel: View {
    let title: String
    let detail: String
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).monospacedDigit()
                if !enabled { Text("aus").font(.caption).foregroundStyle(.secondary) }
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .opacity(enabled ? 1 : 0.6)
    }
}

/// Zwei Zahlenfelder (Minimum/Maximum); leer = keine Grenze.
private struct ThresholdRow: View {
    let metric: Metric
    @Binding var threshold: Threshold
    let notInstalled: Bool

    private var format: FloatingPointFormatStyle<Double> {
        .number.precision(.fractionLength(0...MetricFormat.decimals(metric))).locale(MetricFormat.locale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(metric.title)
                    if !metric.unit.isEmpty { Text("(\(metric.unit))").foregroundStyle(.secondary) }
                }
                Spacer()
                if notInstalled { Text("nicht verbaut").font(.caption).foregroundStyle(.secondary) }
            }
            AdaptiveStack(spacing: 12) {
                field("Min", value: $threshold.min)
                field("Max", value: $threshold.max)
            }
            .disabled(notInstalled)
        }
        .padding(.vertical, 2)
    }

    private func field(_ title: String, value: Binding<Double?>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // Sichtbare Beschriftung: gefüllt zeigt das Feld nur die Zahl, sonst wäre Min/Max bei untereinander stehenden Feldern nicht erkennbar.
            Text(title).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            textField(title, value: value)
        }
    }

    private func textField(_ title: String, value: Binding<Double?>) -> some View {
        TextField(title, value: value, format: format, prompt: Text("\(title): keine Grenze"))
            .textFieldStyle(.roundedBorder)
            #if os(iOS)
            .keyboardType(.numbersAndPunctuation)
            #endif
            .accessibilityLabel("\(title) \(metric.title)")
    }
}

/// Beschriftung für `Stepper`: nebeneinander bei normaler Schrift, untereinander bei den Barrierefreiheitsstufen.
/// `LabeledContent` neben den Stepper-Knöpfen ließ dem Titel bei größter Schrift kaum Breite (Umbruch Zeichen für Zeichen).
private struct StepperLabel: View {
    let title: String
    let value: String

    var body: some View {
        AdaptiveStack(spacing: 4) {
            Text(title)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(.secondary)
        }
    }
}
