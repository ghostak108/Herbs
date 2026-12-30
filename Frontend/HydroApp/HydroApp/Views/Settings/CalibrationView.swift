import SwiftUI

/// Assistent „Anderen Dünger verwenden“ (nur Entwicklermodus) in fünf Schritten, im gemeinsamen Rahmen `WizardPage`:
/// 1 Messbecher, 2 Schlauch, 3 Testlauf, 4 Menge ablesen, 5 Name und Speichern.
/// Ergebnis ist eine `user`-Kalibrierung (`steps_per_ml` + Düngername, API.md Abschnitt 8).
struct CalibrationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: CalibrationModel
    @State private var asksStop = false

    init(app: AppState) {
        _model = State(initialValue: CalibrationModel(app: app))
    }

    var body: some View {
        WizardShell(title: "Anderer Dünger", closeTitle: "Schließen", closeSymbol: "xmark", close: { if isRunning { asksStop = true } else { dismiss() } }) {
            WizardPage(title: "Anderer Dünger", step: model.stepNumber, count: CalibrationModel.stepCount, page: pageKey, problem: model.saveFailure ?? model.runProblem,
                       primary: primary, secondary: secondary) { top in
                MeasuringCup(fill: fill, hose: hose, done: isDone).padding(.top, top + 4).padding(.bottom, 8)
            } content: {
                ZStack(alignment: .topLeading) { stepContent }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: pageKey)
            }
            .keyboardDoneButton()
            .environment(\.hasKeyboardRow, true)
            .haptic(on: HapticState(step: model.stepNumber, done: isDone)) { old, new in
                new.done && !old.done ? .success : new.step != old.step ? .selection : nil
            }
            .feedbackOverlay(model.control.feedback.flatMap { $0.kind == .failure ? $0 : nil }, dismiss: { model.control.dismissFeedback() }) {
                FeedbackBanner(feedback: $0) { model.control.dismissFeedback() }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
        .interactiveDismissDisabled(isBusy)
        // Schließen ließe die Pumpe weiterlaufen, ohne Knopf zum Abbrechen.
        .alert("Pumpe läuft. Testlauf stoppen?", isPresented: $asksStop) {
            Button("Weiter messen", role: .cancel) {}
            Button("Stoppen und schließen", role: .destructive) { Task { if await model.stopRun() { dismiss() } } }
        }
        .onChange(of: isRunning) { _, running in if !running { asksStop = false } }
    }

    /// Schritt und Abschluss gemeinsam: am Ende nur „Erfolg“, nicht zusätzlich der Schrittwechsel.
    private struct HapticState: Equatable { var step: Int; var done: Bool }

    private var isDone: Bool { if case .done = model.phase { true } else { false } }

    private var isRunning: Bool { if case .running = model.phase { true } else { false } }

    private struct PageKey: Equatable { var step: Int; var running: Bool; var done: Bool }
    private var pageKey: PageKey { PageKey(step: model.stepNumber, running: isRunning, done: isDone) }

    private var fill: MeasuringCup.Fill {
        switch model.phase {
        case .ready: .empty
        case .running(let estimate): .filling(estimate > 0 ? estimate : model.runSeconds)
        case .measuring, .saving, .done: .full
        }
    }

    /// Der Schlauch hängt ab Schritt 2 im Becher, bis abgelesen wird.
    private var hose: Bool { model.stepNumber == 2 || model.stepNumber == 3 }

    private var isBusy: Bool {
        switch model.phase {
        case .running, .saving: true
        default: false
        }
    }

    // MARK: Schritte

    private var swap: AnyTransition { .swap(reduceMotion: reduceMotion) }

    @ViewBuilder private var stepContent: some View {
        if case .done(let value) = model.phase {
            WizardStep(title: "\(SettingsRules.cleanedFertilizerName(model.fertilizerName) ?? "Dünger") ist eingerichtet",
                       text: "Gespeichert: \(SettingsRules.number(value)) Schritte/ml. Dosierungen rechnen ab sofort damit. Bei anderer Konzentration passt sich das Ziel der Automatik nicht von selbst an. Einstellen lässt es sich in der App noch nicht.")
                .transition(swap)
        } else {
            switch model.stepNumber {
            case 1:
                WizardStep(title: "Messbecher bereitstellen",
                           text: "Stelle einen Messbecher mit ml-Skala neben das Gerät. Zum Testen am besten Wasser statt Dünger nehmen.") {
                    Label("Ein anderer Dünger hat eine andere Konzentration. Das Gerät dosiert nach Milliliter, das Ziel der Automatik passt sich nicht von selbst an. Einstellen lässt es sich in der App noch nicht.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(HydroColors.sunText).fixedSize(horizontal: false, vertical: true)
                }
                .transition(swap)
            case 2:
                WizardStep(title: "Schlauch in den Becher",
                           text: "Nimm den Dosierschlauch aus dem Tank und halte das Ende in den Messbecher. Der Schlauch soll bereits gefüllt sein, sonst fehlt Menge.")
                    .transition(swap)
            case 3:
                if case .running(let estimate) = model.phase { runningContent(estimate).transition(swap) } else { readyContent.transition(swap) }
            case 4: measureContent.transition(swap)
            default: nameContent.transition(swap)
            }
        }
    }

    private var readyContent: some View {
        WizardStep(title: "Testlauf starten",
                   text: "Die Pumpe läuft etwa \(SettingsRules.number(model.runSeconds)) Sekunden." + (model.expectedMl.map { " Sie fördert dabei ungefähr \(SettingsRules.number($0.rounded())) ml." } ?? "")) {
            Stepper(value: Bindable(model).steps, in: 100...max(model.maxSteps, 100), step: 100) {
                HerbsValueRow("Schritte", value: SettingsRules.number(Double(model.steps)))
            }
            Text("1 Schritt = 10 ms Laufzeit. Mehr Schritte geben eine genauere Messung.")
                .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            if let problem = model.runProblem {
                Label { Text(problem) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HydroColors.sunText) }
                    .font(.callout).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func runningContent(_ estimate: Double) -> some View {
        WizardStep(title: "Die Pumpe läuft",
                   text: (estimate > 0 ? "Etwa \(estimate.rounded().clampedInt) Sekunden für \(SettingsRules.number(Double(model.steps))) Schritte. " : "Bitte warten. ")
                       + "Das Bild zeigt die Zeit, nicht die Menge.")
    }

    private var measureContent: some View {
        WizardStep(title: "Menge ablesen", text: "Lies die Menge im Becher ab und gib sie in Millilitern ein.") {
            TextField("Gemessene Menge in ml", text: Bindable(model).measuredText)
                .herbsField(fill: HydroColors.card)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .accessibilityLabel("Gemessene Menge in Millilitern")
            if let proposal = model.proposal {
                Text("Neuer Wert: \(SettingsRules.number(proposal)) Schritte/ml")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            } else if !model.measuredText.isEmpty {
                Text("Bitte eine Menge größer als 0 eingeben, z. B. 14,3.").font(.hydroCaption).foregroundStyle(HydroColors.alert)
            }
            if let warning = model.warning {
                Label { Text(warning) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HydroColors.sunText) }
                    .font(.callout)
            }
        }
    }

    private var nameContent: some View {
        WizardStep(title: "Wie heißt der Dünger?", text: "Der Name erscheint danach in den Einstellungen.") {
            TextField("Name des Düngers", text: Bindable(model).fertilizerName)
                .herbsField(fill: HydroColors.card)
                .accessibilityLabel("Name des Düngers")
            if let proposal = model.proposal {
                Text("Wert: \(SettingsRules.number(proposal)) Schritte/ml · Höchstens \(SettingsRules.maxFertilizerNameLength) Zeichen")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
            if let failure = model.saveFailure {
                Label(failure, systemImage: "exclamationmark.octagon.fill").font(.callout).foregroundStyle(HydroColors.alert)
            }
        }
    }

    // MARK: Knöpfe

    private var primary: WizardButton {
        switch model.phase {
        case .ready where model.introPage < 2: WizardButton(title: "Weiter") { model.next() }
        case .ready: WizardButton(title: "Testlauf starten", symbol: "play.fill", enabled: !model.control.isSending && !model.startLocked) { Task { await model.startRun() } }
        case .running: WizardButton(title: "Lauf abbrechen", symbol: "stop.fill", kind: .alert) { Task { await model.stopRun() } }
        case .saving: WizardButton(title: "Sichere im Gerät …", enabled: false) {}
        case .measuring where model.naming:
            WizardButton(title: model.warning == nil ? "Speichern" : "Trotzdem speichern", symbol: "checkmark", enabled: model.canSave) { Task { await model.save() } }
        case .measuring: WizardButton(title: "Weiter", enabled: model.proposal != nil) { model.proceedToNaming() }
        case .done: WizardButton(title: "Fertig", symbol: "checkmark") { dismiss() }
        }
    }

    private var secondary: WizardButton? {
        switch model.phase {
        case .ready: model.introPage > 0 ? WizardButton(title: "Zurück", kind: .secondary) { model.back() } : nil
        case .running, .done: nil
        case .saving: WizardButton(title: "Zurück", kind: .secondary, enabled: false) {}
        case .measuring where model.naming: WizardButton(title: "Zurück", kind: .secondary) { model.back() }
        case .measuring: WizardButton(title: "Noch einmal messen", kind: .secondary) { model.restart() }
        }
    }
}
