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
