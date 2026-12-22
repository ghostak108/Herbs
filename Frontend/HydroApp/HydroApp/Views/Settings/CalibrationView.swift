import SwiftUI

/// Assistent „Anderen Dünger verwenden“ (nur Entwicklermodus) in fünf großen Schritten:
/// 1 Messbecher, 2 Schlauch, 3 Testlauf, 4 Menge ablesen, 5 Name und Speichern.
/// Ergebnis ist eine `user`-Kalibrierung (`steps_per_ml` + Düngername, API.md Abschnitt 8).
struct CalibrationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: CalibrationModel

    init(app: AppState) {
        _model = State(initialValue: CalibrationModel(app: app))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if case .done(let value) = model.phase {
                        doneCard(value)
                    } else {
                        progressHeader
                        stepCard
                    }
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.stepNumber)
            }
            .background(HerbsColors.paper.ignoresSafeArea())
            // Knöpfe unten fest: Wechselt die Karte ihre Höhe, springt der Knopf nicht unter dem Finger weg.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isDone {
                    actions
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: 560).frame(maxWidth: .infinity)
                        .background(HerbsColors.paper)
                }
            }
            .keyboardDoneButton()
            .hapticOnChange(model.stepNumber)
            .sensoryFeedback(.success, trigger: isDone)
            .feedbackOverlay(model.control.feedback.flatMap { $0.kind == .failure ? $0 : nil }, dismiss: { model.control.dismissFeedback() }) {
                FeedbackBanner(feedback: $0) { model.control.dismissFeedback() }
            }
            .navigationTitle("Anderer Dünger")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? "Fertig" : "Schließen") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 560)
        #endif
        .interactiveDismissDisabled(isBusy)
    }

    private var isDone: Bool { if case .done = model.phase { true } else { false } }

    private var isBusy: Bool {
        switch model.phase {
        case .running, .saving: true
        default: false
        }
    }

    // MARK: Kopf mit Fortschritt

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Schritt \(model.stepNumber) von \(CalibrationModel.stepCount)")
                .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                .contentTransition(.numericText())
            ProgressView(value: Double(model.stepNumber), total: Double(CalibrationModel.stepCount))
                .tint(HydroColors.green)
                .accessibilityHidden(true)
        }
    }

    // MARK: Schrittkarte (eine Karte, der Inhalt wechselt)

    private var stepCard: some View {
        HerbsCard(ornament: false, accent: HydroColors.green) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(HydroColors.green)
                    .accessibilityHidden(true)
                Text(title).herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                stepContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var symbol: String {
        switch model.stepNumber {
        case 1: "cup.and.saucer"
        case 2: "arrow.down.to.line"
        case 3: "drop.fill"
        case 4: "ruler"
        default: "checkmark.seal"
        }
    }

    private var title: String {
        switch model.stepNumber {
        case 1: "Messbecher bereitstellen"
        case 2: "Schlauch in den Becher"
        case 3: model.phase == .ready ? "Testlauf starten" : "Pumpe läuft …"
        case 4: "Menge ablesen"
        default: "Name und Speichern"
        }
    }

    @ViewBuilder private var stepContent: some View {
        switch model.stepNumber {
        case 1:
            text("Stelle einen Messbecher mit ml-Skala neben das Gerät. Zum Testen am besten Wasser statt Dünger nehmen.")
            warningNote("Ein anderer Dünger hat eine andere Konzentration. Das Gerät dosiert nach Milliliter; das Ziel der Automatik musst du selbst darauf anpassen.")
        case 2:
            text("Nimm den Dosierschlauch aus dem Tank und halte das Ende in den Messbecher. Der Schlauch soll bereits gefüllt sein, sonst fehlt Menge.")
        case 3: runContent
        case 4: measureContent
        default: nameContent
        }
    }

    private var runContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.phase == .ready {
                text("Die Pumpe läuft etwa \(SettingsRules.number(model.runSeconds)) Sekunden. Sie fördert dabei grob 14 ml (Rechnung, nicht gemessen).")
                Text("1 Schritt = 10 ms Laufzeit. Mehr Schritte geben eine genauere Messung.")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                Stepper(value: Bindable(model).steps, in: 100...max(model.maxSteps, 100), step: 100) {
                    LabeledContent("Schritte", value: "\(model.steps)")
                }
            } else if case .running(let estimate) = model.phase {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(estimate > 0 ? "Etwa \(estimate.rounded().clampedInt) s für \(model.steps) Schritte." : "Bitte warten …")
                        .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        }
    }

    private var measureContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            text("Lies die Menge im Becher ab und gib sie in Millilitern ein.")
            TextField("Gemessene Menge in ml", text: Bindable(model).measuredText)
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .accessibilityLabel("Gemessene Menge in Millilitern")
            if let proposal = model.proposal {
                Text("Neuer Wert: \(SettingsRules.number(proposal)) Schritte/ml")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            } else if !model.measuredText.isEmpty {
                Text("Bitte eine Menge größer als 0 eingeben, z. B. 14,3.").font(.hydroCaption).foregroundStyle(.red)
            }
            if let warning = model.warning {
                Label { Text(warning) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .font(.callout)
            }
        }
    }

    private var nameContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            text("Wie heißt der Dünger? Der Name erscheint danach in den Einstellungen.")
            TextField("Name des Düngers", text: Bindable(model).fertilizerName)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Name des Düngers")
            if let proposal = model.proposal {
                Text("Wert: \(SettingsRules.number(proposal)) Schritte/ml · Höchstens \(SettingsRules.maxFertilizerNameLength) Zeichen")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
            if let failure = model.saveFailure {
                Label(failure, systemImage: "exclamationmark.octagon.fill").font(.callout).foregroundStyle(.red)
            }
            if model.phase == .saving { ProgressView("Sichere im Gerät …") }
        }
    }

    // MARK: Knöpfe

    /// Zwei feste Plätze (Hauptknopf, Nebenknopf): Der Hauptknopf bleibt in jedem Schritt an derselben Stelle.
    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            switch model.phase {
            case .ready:
                if model.introPage < 2 {
                    primary("Weiter", systemImage: "arrow.right") { model.next() }
                } else {
                    primary("Testlauf starten", systemImage: "play.circle.fill") { Task { await model.startRun() } }
                        .disabled(model.control.isSending)
                }
                secondary(model.introPage > 0 ? "Zurück" : nil) { model.back() }
            case .running:
                Button(role: .destructive) { Task { await model.stopRun() } } label: {
                    Label("Lauf abbrechen", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                secondary(nil) {}
            case .measuring, .saving:
                if model.naming || model.phase == .saving {
                    primary(model.warning == nil ? "Speichern" : "Trotzdem speichern", systemImage: "checkmark.circle.fill") { Task { await model.save() } }
                        .disabled(!model.canSave)
                    secondary("Zurück") { model.back() }.disabled(model.phase == .saving)
                } else {
                    primary("Weiter", systemImage: "arrow.right") { model.proceedToNaming() }
                        .disabled(model.proposal == nil)
                    secondary("Noch einmal messen") { model.restart() }
                }
            case .done:
                EmptyView()
            }
        }
    }

    private func primary(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: systemImage).foregroundStyle(HydroColors.onAccent).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).controlSize(.large)
    }

    /// `nil` = Platz bleibt frei (unsichtbar, nicht bedienbar), damit nichts springt.
    private func secondary(_ title: String?, action: @escaping () -> Void) -> some View {
        Button(title ?? "Zurück", action: action).buttonStyle(.bordered).controlSize(.large).frame(maxWidth: .infinity)
            .opacity(title == nil ? 0 : 1).disabled(title == nil).accessibilityHidden(title == nil)
    }

    private func text(_ string: String) -> some View {
        Text(string).font(.body).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func warningNote(_ string: String) -> some View {
        Label(string, systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Fertig

    private func doneCard(_ value: Double) -> some View {
        HerbsCard(ornament: false, accent: HydroColors.green) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(HydroColors.green)
                Text("\(SettingsRules.cleanedFertilizerName(model.fertilizerName) ?? "Dünger") ist eingerichtet")
                    .herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                Text("Gespeichert: \(SettingsRules.number(value)) Schritte/ml. Dosierungen rechnen ab sofort damit. Stelle bei Bedarf das Ziel der Automatik auf die Konzentration dieses Düngers ein.")
                    .font(.body).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fadeInOnAppear()
    }
}
