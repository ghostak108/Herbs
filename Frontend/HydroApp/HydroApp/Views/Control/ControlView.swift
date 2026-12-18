import SwiftUI

/// Steuerung: Tauchpumpe (Zeitplan/An/Aus) und Dosierpumpe (Menge in ml, Bestätigung, Stopp).
/// Die Ansicht begrenzt nur die Eingabe; die Prüfungen macht das Gerät, Ablehnungen erscheinen als Meldung.
struct ControlView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ControlContent(app: app)
    }
}

private enum PendingAction: Identifiable {
    case dose(ml: Double)
    case circulationOff

    var id: String {
        switch self {
        case .dose(let ml): "dose-\(ml)"
        case .circulationOff: "circulation-off"
        }
    }
}

private struct ControlContent: View {
    @Environment(AppState.self) private var app
    @State private var model: ControlModel
    @State private var pending: PendingAction?

    init(app: AppState) {
        _model = State(initialValue: ControlModel(app: app))
    }

    private var maxVolume: Double? { ControlRules.maxVolumeMl(app.settings) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let state = app.state {
                    circulationSection(state.actuators.circulation)
                    dosingSection(state.actuators.dosing)
                } else {
                    NoConnectionView()
                }
            }
            .padding()
        }
        .background(HerbsColors.paper)
        .navigationTitle("Steuerung")
        .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { FeedbackBanner(feedback: $0) { model.dismissFeedback() } }
        .onChange(of: maxVolume, initial: true) { _, newMax in
            if let newMax { model.volumeMl = ControlRules.clamp(model.volumeMl, max: newMax) }
        }
        .confirmationDialog(title(for: pending), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { action in
            switch action {
            case .dose:
                Button("Dosieren") { Task { await model.startDosing() } }
            case .circulationOff:
                Button("Tauchpumpe ausschalten", role: .destructive) { Task { await model.setCirculation(.off) } }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { action in
            Text(message(for: action))
        }
    }

    // MARK: Tauchpumpe

    private func circulationSection(_ circulation: Circulation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CirculationCard(circulation: circulation)
            AdaptiveStack(spacing: 8) {
                modeButton("Zeitplan", mode: .auto, current: circulation.mode == .auto) { Task { await model.setCirculation(.auto) } }
                modeButton("An", mode: .on, current: circulation.mode == .on) { Task { await model.setCirculation(.on) } }
                modeButton("Aus", mode: .off, current: circulation.mode == .off) { pending = .circulationOff }
            }
            Text("„An“ und „Aus“ gelten, bis „Zeitplan“ gewählt wird oder das Gerät neu startet.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func modeButton(_ title: String, mode: CirculationSetMode, current: Bool, action: @escaping () -> Void) -> some View {
        if current {
            Button(action: action) { Text(title).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).disabled(model.isSending)
        } else {
            Button(action: action) { Text(title).frame(maxWidth: .infinity) }.buttonStyle(.bordered).disabled(model.isSending)
        }
    }

    // MARK: Dosierpumpe

    private func dosingSection(_ dosing: Dosing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DosingCard(dosing: dosing, maxPerHourMl: app.settings?.dosing.maxPerHourMl)
            if dosing.state == .running {
                Button(role: .destructive) { Task { await model.stopDosing() } } label: {
                    Label("Dosierung stoppen", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red).disabled(model.isSending)
            }
            if let maxVolume {
                Stepper(value: Bindable(model).volumeMl, in: ControlRules.minVolumeMl...maxVolume, step: ControlRules.volumeStepMl) {
                    Text("Menge: \(ControlRules.number(model.volumeMl)) ml").monospacedDigit()
                }
                Text("Erlaubt: \(ControlRules.number(ControlRules.minVolumeMl)) bis \(ControlRules.number(maxVolume)) ml je Dosierung. Weitere Grenzen (Stundenmenge, Abstand, Tankstand) prüft das Gerät.")
                    .font(.caption).foregroundStyle(.secondary)
                Button { pending = .dose(ml: model.volumeMl) } label: {
                    Label("Dosieren …", systemImage: "eyedropper").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).disabled(model.isSending)
            } else {
                Text("Grenzwerte der Dosierung noch nicht geladen.").font(.caption).foregroundStyle(.secondary)
            }
            if model.isSending { ProgressView("Sende an Gerät …").font(.caption) }
        }
    }

    // MARK: Dialogtexte

    private func title(for action: PendingAction?) -> String {
        switch action {
        case .dose(let ml): "\(ControlRules.number(ml)) ml dosieren?"
        case .circulationOff: "Tauchpumpe ausschalten?"
        case nil: ""
        }
    }

    private func message(for action: PendingAction) -> String {
        switch action {
        case .dose(let ml):
            "Es werden \(ControlRules.number(ml)) ml Dünger in den Tank gefördert. Das Gerät kann die Dosierung ablehnen."
        case .circulationOff:
            "Die Pumpe bleibt aus, bis du „Zeitplan“ oder „An“ wählst. Die Nährlösung wird dann nicht umgewälzt."
        }
    }
}

struct FeedbackBanner: View {
    let feedback: ControlFeedback
    let dismiss: () -> Void

    private var isSuccess: Bool { feedback.kind == .success }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.octagon.fill")
                .foregroundStyle(isSuccess ? Color.green : Color.red)
            Text(feedback.text).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Meldung schließen")
        }
        .cardBackground(tint: isSuccess ? .green : .red)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isSuccess ? "Erfolg: \(feedback.text)" : "Fehler: \(feedback.text)")
    }
}
