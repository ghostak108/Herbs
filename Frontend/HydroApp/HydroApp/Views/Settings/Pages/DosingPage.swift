import SwiftUI

/// Entwicklermodus, Unterseite „Dosierung“: Höchstmengen, Mindestabstand, Kalibrierung.
struct DosingPage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @State private var showCalibration = false
    @State private var confirmFactoryReset = false
    @State private var resetFailure: String?

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            if let s = model.draft { dosingSection(s) }
        }
        .settingsPage(SettingsPage.dosing.title, model: model)
        .confirmationDialog("Zurück auf Werk?", isPresented: $confirmFactoryReset, titleVisibility: .visible) {
            Button("Werkseinstellung wiederherstellen", role: .destructive) {
                Task { resetFailure = await CalibrationModel(app: app).resetToFactory() }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die eigene Kalibrierung wird ersetzt.")
        }
        .sheet(isPresented: $showCalibration) {
            CalibrationView(app: app)
        }
    }

    private func dosingSection(_ s: DeviceSettings) -> some View {
        let hard = s.hardLimits
        let steps = app.settings?.dosing.stepsPerMl ?? s.dosing.stepsPerMl
        return Section {
            Stepper(value: model.binding(\.dosing.maxSingleMl, fallback: s.dosing.maxSingleMl), in: 0.1...hard.maxSingleMl, step: 0.1) {
                StepperLabel(title: "Höchstmenge je Dosierung", value: "\(SettingsRules.number(model.draft?.dosing.maxSingleMl ?? 0)) ml")
            }
            Stepper(value: model.binding(\.dosing.maxPerHourMl, fallback: s.dosing.maxPerHourMl), in: 0.1...hard.maxPerHourMl, step: 0.5) {
                StepperLabel(title: "Höchstmenge je Stunde", value: "\(SettingsRules.number(model.draft?.dosing.maxPerHourMl ?? 0)) ml")
            }
            Stepper(value: model.binding(\.dosing.minIntervalS, fallback: s.dosing.minIntervalS), in: 0...86_400, step: 10) {
                StepperLabel(title: "Mindestabstand", value: "\(model.draft?.dosing.minIntervalS ?? 0) s")
            }
            HerbsToggleRow(isOn: model.binding(\.dosing.requireCirculation, fallback: s.dosing.requireCirculation)) { Text("Nur bei laufender Tauchpumpe dosieren") }
            HerbsValueRow("Kalibrierung", value: steps > 0 ? "\(SettingsRules.number(steps)) Schritte/ml" : "nicht kalibriert")
            Button { showCalibration = true } label: {
                Label("Düngerpumpe einmessen …", systemImage: "scalemass")
            }
            if SettingsRules.canResetToFactory(s.dosing) {
                Button(role: .destructive) { confirmFactoryReset = true } label: {
                    Label("Zurück auf Werk", systemImage: "arrow.uturn.backward").foregroundStyle(HydroColors.alert)
                }
            }
            if let resetFailure { Label(resetFailure, systemImage: "exclamationmark.octagon.fill").font(.callout).foregroundStyle(HydroColors.alert) }
        } header: {
            HerbsIntro(SettingsPage.dosing.intro)
        } footer: {
            Text("1 Schritt = 10 ms Laufzeit der Düngerpumpe. Die festen Grenzen des Geräts: höchstens \(SettingsRules.number(hard.maxSingleMl)) ml je Dosierung und \(SettingsRules.number(hard.maxPerHourMl)) ml je Stunde. Die Kalibrierung wird sofort ins Gerät geschrieben, alles andere erst mit „Sichern“.")
                .foregroundStyle(HydroColors.inkSecondary)
        }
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
            Text(value).foregroundStyle(HydroColors.inkSecondary)
        }
    }
}
