import SwiftUI

/// Grenzwerte im Standardmodus: je Messgröße zwei Schalter („Zu kalt“ / „Zu warm“) unter dem Titel „Benachrichtigen, wenn …“, darunter Slider
/// und −/+-Knöpfe. Aus = keine Grenze. Die Zahlenfelder bleiben dem Entwicklermodus (`ThresholdRow`).
struct ThresholdSliderRow: View {
    let metric: Metric
    @Binding var threshold: Threshold
    let notInstalled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveStack(spacing: 2) {
                Text(HomeRules.title(for: metric)).font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
                if notInstalled {
                    Spacer(minLength: 0)
                    Text("nicht verbaut").font(.caption).foregroundStyle(.secondary)
                }
            }
            bound(.lower, value: $threshold.min, other: threshold.max)
            bound(.upper, value: $threshold.max, other: threshold.min)
        }
        .padding(.vertical, 4)
        .disabled(notInstalled)
    }

    private func bound(_ side: ThresholdRules.Bound, value: Binding<Double?>, other: Double?) -> some View {
        let word = ThresholdRules.word(for: metric, bound: side)
        return VStack(alignment: .leading, spacing: 6) {
            // Eigener Text statt Toggle-Titel: bei größter Schrift bricht er um, statt mit „…“ abgeschnitten zu werden.
            HerbsToggleRow(isOn: Binding(
                get: { value.wrappedValue != nil },
                set: { on in value.wrappedValue = on ? ThresholdRules.startValue(for: metric, bound: side, other: other) : nil })) {
                Text(word.prefix(1).uppercased() + word.dropFirst()).fixedSize(horizontal: false, vertical: true)
            }
            if let current = value.wrappedValue {
                let range = ThresholdRules.sliderRange(for: metric, bound: side, current: current, other: other)
                let step = ThresholdRules.step(for: metric)
                HStack(spacing: 10) {
                    stepButton("minus", label: "Weniger", enabled: current > range.lowerBound) {
                        value.wrappedValue = max(range.lowerBound, ThresholdRules.snap(current - step, metric: metric))
                    }
                    Slider(value: Binding(get: { current },
                                          set: { value.wrappedValue = ThresholdRules.snap($0, metric: metric) }),
                           in: range, step: step)
                        .tint(HydroColors.green)
                        .accessibilityLabel("\(HomeRules.title(for: metric)), benachrichtigen bei \(word)")
                    stepButton("plus", label: "Mehr", enabled: current < range.upperBound) {
                        value.wrappedValue = min(range.upperBound, ThresholdRules.snap(current + step, metric: metric))
                    }
                }
                // Leichtes Ticken je Raststufe (Slider und −/+), Zahl rollt mit.
                .hapticOnChange(current)
                Text(MetricFormat.withUnit(current, for: metric))
                    .font(.callout.monospacedDigit()).foregroundStyle(HydroColors.inkSecondary)
                    .rollingNumber(current)
            }
        }
    }

    private func stepButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(minWidth: 28, minHeight: 28)
        }
        .buttonStyle(.bordered)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
