import SwiftUI

/// Steuerung (Entwicklermodus): Tauchpumpe (Zeitplan/An/Aus), Düngerpumpe (Menge in ml, Bestätigung, Stopp) und Düngeautomatik (Ein/Aus, Sperrgrund), je eine Karte wie in der Pflege.
/// Die Ansicht begrenzt nur die Eingabe; die Prüfungen macht das Gerät, Ablehnungen erscheinen als Meldung. Sätze: `ControlStatusRules`.
struct ControlView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ControlContent(app: app)
    }
}

private struct ControlContent: View {
    @Environment(AppState.self) private var app
    @State private var model: ControlModel
    @State private var asksDose = false

    init(app: AppState) {
        _model = State(initialValue: ControlModel(app: app))
    }

    private var maxVolume: Double? { ControlRules.maxVolumeMl(app.settings) }
    private var amount: String { "\(ControlRules.number(model.volumeMl)) ml" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageIntro(text: "Pumpen und Düngeautomatik schalten.", notice: app.state == nil ? nil : HomeRules.notCurrent(app.dataStatus)?.headline)
                if let state = app.state {
                    // Alle halbe Minute neu rechnen, damit die Restzeit der Pause nicht veraltet.
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in circulationCard(state.actuators.circulation, now: timeline.date) }
                    dosingCard(state.actuators.dosing)
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in autoCard(state.autoDosing, now: timeline.date) }
                } else {
                    NoConnectionView(place: .inline)
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper)
        .navigationTitle("Steuerung")
        .hapticOnChange(model.quietSuccesses)
        .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { FeedbackBanner(feedback: $0) { model.dismissFeedback() } }
        .onChange(of: maxVolume, initial: true) { _, newMax in
            if let newMax { model.volumeMl = ControlRules.clamp(model.volumeMl, max: newMax) }
        }
        // Bricht die Verbindung ab, während die Frage offen ist, verschwindet sie: Bestätigt wird nur mit frischem Stand.
        .onChange(of: app.dataStatus.allowsDosing) { _, allowed in if !allowed { asksDose = false } }
        // Alles steht im Titel: Der graue Zusatztext des Systems hat nur 2,7 : 1 (gemessen, C63).
        .alert("\(amount) Dünger in den Tank geben?", isPresented: $asksDose) {
            Button("Abbrechen", role: .cancel) {}
            Button("Dosieren") { Task { await model.startDosing() } }
        }
    }

    // MARK: Tauchpumpe

    private func circulationCard(_ circulation: Circulation, now: Date) -> some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 14) {
                StatusHeader(title: "Tauchpumpe",
                             status: status(ControlStatusRules.circulationLine(circulation, data: app.dataStatus, receivedAt: app.lastDataAt, now: now)),
                             reserved: ControlStatusRules.reservedCirculation.map { status($0) })
                AdaptiveStack(spacing: 8) {
                    modeButton("Zeitplan", mode: .auto, current: circulation.mode == .auto)
                    modeButton("An", mode: .on, current: circulation.mode == .on)
                    modeButton("Aus", mode: .off, current: circulation.mode == .off)
                }
                note("„An“ gilt, bis du „Zeitplan“ wählst. „Aus“ pausiert 1 Stunde.")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func modeButton(_ title: String, mode: CirculationSetMode, current: Bool) -> some View {
        Button { Task { await model.setCirculation(mode) } } label: { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(PillButtonStyle(kind: current ? .primary : .soft, compact: true))
            .disabled(model.isSending || !app.dataStatus.allowsSwitching)
            // „An“ allein sagt nicht, was angeht; die Auswahl ist sonst nur an der Farbe zu erkennen.
            .accessibilityLabel("Tauchpumpe: \(title)")
            .accessibilityInputLabels([title, "Tauchpumpe \(title)"])
            .accessibilityAddTraits(current ? .isSelected : [])
    }

    // MARK: Düngerpumpe

    /// „Menge“ und „Noch …“ braucht man nie gleichzeitig: Sie teilen sich eine Zeile. So liegt „Stoppen“ genau dort, wo eben „Dosieren“ lag (C63).
    private func dosingCard(_ dosing: Dosing) -> some View {
        let running = dosing.state == .running
        return HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 14) {
                StatusHeader(title: "Düngerpumpe", status: status(ControlStatusRules.dosingLine(dosing, data: app.dataStatus), idle: dosing.state == .idle))
                ZStack(alignment: .leading) {
                    Stepper(value: Bindable(model).volumeMl, in: ControlRules.minVolumeMl...(maxVolume ?? model.volumeMl), step: ControlRules.volumeStepMl) {
                        Text("Menge: \(amount)")
                    }
                    .disabled(maxVolume == nil || !app.dataStatus.allowsDosing)
                    .opacity(running ? 0 : 1).accessibilityHidden(running)
                    Text("Noch \(ControlRules.number(dosing.remainingMl)) ml").opacity(running ? 1 : 0).accessibilityHidden(!running)
                }
                .monospacedDigit().foregroundStyle(HydroColors.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                Button { if running { Task { await model.stopDosing() } } else { asksDose = true } } label: {
                    Label(running ? "Dosierung stoppen" : "Dosieren …", systemImage: running ? "stop.fill" : "eyedropper")
                }
                .buttonStyle(PillButtonStyle(kind: running ? .alert : .primary))
                // „Stoppen“ ist nie gesperrt, auch nicht, solange ein anderer Befehl wartet (C04).
                .disabled(!running && (model.isSending || maxVolume == nil || !app.dataStatus.allowsDosing))
                note(limits(dosing))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func limits(_ dosing: Dosing) -> String {
        let hour = ControlStatusRules.hourText(dosing, maxPerHourMl: app.settings?.dosing.maxPerHourMl)
        guard let maxVolume else { return hour + " Die Grenzen sind noch nicht geladen." }
        return "\(hour) Je Gabe \(ControlRules.number(ControlRules.minVolumeMl)) bis \(ControlRules.number(maxVolume)) ml, alles Weitere prüft das Gerät."
    }

    // MARK: Düngeautomatik

    /// Ältere Geräte kennen die Automatik nicht: dann keine Karte.
    @ViewBuilder
    private func autoCard(_ auto: AutoDosingState?, now: Date) -> some View {
        if let line = ControlStatusRules.autoLine(auto, settings: app.settings, data: app.dataStatus, receivedAt: app.lastDataAt, now: now, timeZone: app.deviceTimeZone) {
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 14) {
                    StatusHeader(title: "Düngeautomatik", status: status(line, idle: app.settings?.autoDosing?.enabled == false), reserved: ControlStatusRules.reservedAuto.map { status($0) })
                    HerbsToggleRow(isOn: Binding(get: { app.settings?.autoDosing?.enabled ?? false },
                                                 set: { on in Task { await model.setAutoDosing(enabled: on) } })) {
                        Text("Automatisch düngen").foregroundStyle(HydroColors.ink)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .disabled(ControlStatusRules.autoSwitchLocked(app.settings, data: app.dataStatus, isSending: model.isSending))
                    note(ControlStatusRules.autoNote(auto, data: app.dataStatus, timeZone: app.deviceTimeZone))
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    // MARK: Gemeinsames

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(HydroColors.inkSecondary)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `idle`: „Bereit“ und eine ausgeschaltete Automatik sind kein unbekannter Zustand, bekommen also nicht dessen gestrichelten Kreis.
    private func status(_ line: CareLine, idle: Bool = false) -> StatusHeader.Status {
        .init(line, symbol: idle && line.level == .unknown && app.dataStatus == .current ? "pause.circle.fill" : nil)
    }
}

struct FeedbackBanner: View {
    let feedback: ControlFeedback
    let dismiss: () -> Void

    private var isSuccess: Bool { feedback.kind == .success }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.octagon.fill")
                .foregroundStyle(isSuccess ? HydroColors.green : HydroColors.alert)
            Text(feedback.text).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Meldung schließen")
        }
        .cardBackground(tint: isSuccess ? HydroColors.green : HydroColors.alert)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isSuccess ? "Erfolg: \(feedback.text)" : "Fehler: \(feedback.text)")
    }
}
