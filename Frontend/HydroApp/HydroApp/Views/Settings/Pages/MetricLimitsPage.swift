import SwiftUI

/// Entwicklermodus: Grenzen eines Messwerts (Min/Max als Zahlenfelder, leer = keine Grenze).
struct MetricLimitsPage: View {
    let metric: Metric
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            Section {
                ThresholdRow(metric: metric, threshold: model.thresholdBinding(metric),
                             notInstalled: app.state?.sensorStatus[metric] == .notInstalled)
            } header: {
                HerbsSectionTitle("Grenzwerte und Alarme")
            } footer: {
                Text("Leer lassen = keine Grenze. Über- oder Unterschreitung löst im Gerät einen Alarm aus; das Dashboard färbt die Kachel danach.")
                    .foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .keyboardDoneButton()
        .settingsPage(metric.title, model: model)
    }
}

/// Zwei Zahlenfelder (Minimum/Maximum); leer = keine Grenze.
private struct ThresholdRow: View {
    let metric: Metric
    @Binding var threshold: Threshold
    let notInstalled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(metric.title)
                    if !metric.unit.isEmpty { Text("(\(metric.unit))").foregroundStyle(HydroColors.inkSecondary) }
                }
                Spacer()
                if notInstalled { Text("nicht verbaut").font(.caption).foregroundStyle(HydroColors.inkSecondary) }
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
        LimitField(title: title, metric: metric, value: value)
    }
}

/// Zahlenfeld mit eigenem Text: Das Zahlenformat von SwiftUI las „2.4“ im Deutschen still als 2,0.
private struct LimitField: View {
    let title: String
    let metric: Metric
    @Binding var value: Double?
    @Environment(SettingsModel.self) private var model
    @State private var text = ""

    private var key: String { "\(metric.rawValue).\(title)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Sichtbare Beschriftung: gefüllt zeigt das Feld nur die Zahl, sonst wäre Min/Max bei untereinander stehenden Feldern nicht erkennbar.
            Text(title).font(.caption).foregroundStyle(HydroColors.inkSecondary).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text("\(title): keine Grenze").foregroundStyle(HydroColors.inkSecondary))
                .herbsField()
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
                .accessibilityLabel("\(title) \(metric.title)")
            let input = SettingsRules.parseLimit(text)
            if let hint = SettingsRules.limitHint(input, metric: metric) {
                // Rot nur, was das Sichern sperrt; „Ungewöhnlich …“ ist ein Rat.
                let blocks = input == .invalid
                // Zeichen im Text: Ein `Label` rückt die Form wie eine Listenzeile ein, der Satz bräche dreimal um.
                Text("\(Image(systemName: blocks ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")) \(hint)")
                    .font(.caption).foregroundStyle(blocks ? HydroColors.alert : HydroColors.sunText).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(hint)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: text) { apply() }
        .onChange(of: value, initial: true) {
            // Nur bei Änderung von außen neu schreiben, nie beim Tippen („2,“ soll stehen bleiben).
            let typed = SettingsRules.parseLimit(text)
            if typed != .invalid, typed != value.map(SettingsRules.LimitInput.value) ?? .empty { reload() }
        }
        .onChange(of: model.resetCount) { reload() }
        .onDisappear { model.setInvalidInput(key, false) }
    }

    private func reload() { text = SettingsRules.limitText(value) }

    private func apply() {
        let input = SettingsRules.parseLimit(text)
        model.setInvalidInput(key, input == .invalid)
        switch input {
        case .empty: if value != nil { value = nil }
        case .value(let v): if value != v { value = v }
        case .invalid: break
        }
    }
}
