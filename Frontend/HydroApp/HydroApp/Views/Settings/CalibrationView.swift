import SwiftUI

/// Kalibrierung der Dosierpumpe in drei Schritten: Lauf starten, Menge messen, `steps_per_ml` sichern.
struct CalibrationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: CalibrationModel

    init(app: AppState) {
        _model = State(initialValue: CalibrationModel(app: app))
    }

    var body: some View {
        NavigationStack {
            Form {
                switch model.phase {
                case .ready: readySection
                case .running(let estimate): runningSection(estimate)
                case .measuring, .saving: measuringSection
                case .done(let value): doneSection(value)
                }
            }
            .herbsForm()
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .keyboardDoneButton()
            .feedbackOverlay(model.control.feedback.flatMap { $0.kind == .failure ? $0 : nil }, dismiss: { model.control.dismissFeedback() }) {
                FeedbackBanner(feedback: $0) { model.control.dismissFeedback() }
            }
            .navigationTitle("Kalibrierung")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.phase == .done(stepsPerMl: model.currentStepsPerMl ?? 0) ? "Fertig" : "Schließen") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
        .interactiveDismissDisabled(isBusy)
    }

    private var isBusy: Bool {
        switch model.phase {
        case .running, .saving: true
        default: false
        }
    }

    // MARK: Schritt 1

    private var readySection: some View {
        Group {
            Section {
                Label("Dosierschlauch aus dem Tank nehmen und in ein Messgefäß halten (am besten mit Wasser statt Dünger).", systemImage: "1.circle")
                Label("Lauf starten: Die Pumpe fördert die Schrittzahl unten.", systemImage: "2.circle")
                Label("Geförderte Menge in ml messen oder wiegen und hier eingeben.", systemImage: "3.circle")
            } header: {
                Text("Ablauf")
            }
            Section {
                Stepper(value: Bindable(model).steps, in: 100...max(model.maxSteps, 100), step: 100) {
                    LabeledContent("Schritte", value: "\(model.steps)")
                }
                if let expected = model.expectedMl, let old = model.currentStepsPerMl {
                    Text("Mit dem bisherigen Wert (\(SettingsRules.number(old)) Schritte/ml) wären das etwa \(SettingsRules.number(expected)) ml.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Höchstens \(model.maxSteps) Schritte (Hardgrenze des Geräts). Mehr Schritte geben eine genauere Messung.")
            }
            Section {
                Button { Task { await model.startRun() } } label: {
                    Label("Kalibrierlauf starten", systemImage: "play.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.control.isSending)
            } footer: {
                Text("Die Pumpe läuft sofort. Das Gerät lehnt den Lauf ab, wenn sie belegt oder der Tank leer ist.")
            }
        }
    }

    // MARK: Lauf

    private func runningSection(_ estimate: Double) -> some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading) {
                    Text("Pumpe läuft …").font(.headline)
                    if estimate > 0 { Text("Etwa \(Int(estimate.rounded())) s für \(model.steps) Schritte.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            Button(role: .destructive) { Task { await model.stopRun() } } label: {
                Label("Lauf abbrechen", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: Schritt 2 und 3

    private var measuringSection: some View {
        Group {
            Section {
                TextField("Gemessene Menge in ml", text: Bindable(model).measuredText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel("Gemessene Menge in Millilitern")
                if let proposal = model.proposal {
                    LabeledContent("Neuer Wert", value: "\(SettingsRules.number(proposal)) Schritte/ml")
                    if let old = model.currentStepsPerMl, old > 0 {
                        LabeledContent("Bisher", value: "\(SettingsRules.number(old)) Schritte/ml")
                    }
                } else if !model.measuredText.isEmpty {
                    Text("Bitte eine Menge größer als 0 eingeben, z. B. 1,43.").font(.caption).foregroundStyle(.red)
                }
                if let warning = model.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                }
                if let failure = model.saveFailure {
                    Label(failure, systemImage: "exclamationmark.octagon.fill").font(.callout).foregroundStyle(.red)
                }
            } header: {
                Text("Gemessene Menge")
            } footer: {
                Text("Neuer Wert = \(model.steps) Schritte ÷ gemessene ml. Komma oder Punkt sind erlaubt.")
            }
            Section {
                Button { Task { await model.save() } } label: {
                    Label(model.warning == nil ? "Übernehmen" : "Trotzdem übernehmen", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.proposal == nil || model.phase == .saving)
                Button("Noch einmal messen") { model.restart() }
                    .disabled(model.phase == .saving)
            } footer: {
                if model.phase == .saving { ProgressView("Sichere im Gerät …") }
            }
        }
    }

    private func doneSection(_ value: Double) -> some View {
        Section {
            Label("Kalibriert: \(SettingsRules.number(value)) Schritte/ml", systemImage: "checkmark.seal.fill")
                .font(.headline).foregroundStyle(.green)
            Text("Der Wert ist im Gerät gespeichert. Dosierungen rechnen ab sofort damit.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
