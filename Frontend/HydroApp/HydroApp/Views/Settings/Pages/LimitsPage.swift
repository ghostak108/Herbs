import SwiftUI

/// Unterseite „Grenzen“ im Standardmodus (C63): je Messwert eine Karte mit einem Regler, für Wasser ein Schalter.
/// Der Entwicklermodus hat stattdessen Zahlenfelder (`DataLimitsPage`).
struct LimitsPage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    /// Messwerte, für die beim Öffnen eine Grenze gespeichert war. Wächst nur: Nach dem Sichern soll keine Karte verschwinden.
    @State private var stored: Set<Metric> = []

    var body: some View {
        SettingsCards(intro: SettingsPage.limits.intro) {
            if model.draft != nil {
                ForEach(SettingsMenu.limitMetrics(sensors: app.state?.sensorStatus, stored: stored)) { metric in
                    LimitCard(metric: metric, threshold: model.thresholdBinding(metric), stored: model.base?.thresholds[metric])
                }
                if app.state?.sensorStatus[.levelPct] != .notInstalled { levelCard }
                SettingsFootnote("Ein Griff ganz am Rand heißt: keine Grenze. Dann kommt dafür auch keine Warnung.")
            }
        }
        .settingsPage(SettingsPage.limits.title, model: model)
        .onChange(of: model.base, initial: true) { _, base in
            guard let base else { return }
            stored.formUnion(Metric.allCases.filter { base.thresholds[$0]?.min != nil || base.thresholds[$0]?.max != nil })
        }
    }

    private var levelCard: some View {
        let level = model.thresholdBinding(.levelPct), saved = model.base?.thresholds[.levelPct]
        return HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 8) {
                LimitTitle(metric: .levelPct)
                HerbsToggleRow(isOn: Binding(
                    get: { level.wrappedValue.min != nil },
                    set: { level.wrappedValue.min = $0 ? saved?.min ?? ThresholdRules.levelMinimum : nil })) {
                    Text("Melden, wenn es zu wenig ist").fixedSize(horizontal: false, vertical: true)
                }
                // Der Schwimmer würde damit dauerhaft warnen: Nur wer so eine Grenze schon hat, kann sie hier abschalten.
                if let high = saved?.max {
                    HerbsToggleRow(isOn: Binding(
                        get: { level.wrappedValue.max != nil },
                        set: { level.wrappedValue.max = $0 ? high : nil })) {
                        Text("Melden, wenn es zu voll ist").fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct LimitTitle: View {
    let metric: Metric

    var body: some View {
        Text(HomeRules.title(for: metric)).font(.herbsTitle).foregroundStyle(HydroColors.ink)
            .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
    }
}

private struct LimitCard: View {
    let metric: Metric
    @Binding var threshold: Threshold
    let stored: Threshold?

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    LimitTitle(metric: metric)
                    ZStack(alignment: .topLeading) {
                        // Der längste Satz hält den Platz frei, damit beim Ziehen nichts verrutscht.
                        Text(ThresholdRules.caption(for: metric, threshold: Threshold(min: nil, max: ThresholdRules.range(for: metric).upperBound)))
                            .hidden().accessibilityHidden(true)
                        Text(ThresholdRules.caption(for: metric, threshold: threshold))
                    }
                    .font(.subheadline.monospacedDigit()).foregroundStyle(HydroColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                RangeSlider(metric: metric, threshold: $threshold, stored: stored)
                HStack(alignment: .top) {
                    Text(ThresholdRules.endWord(for: metric, bound: .lower, value: threshold.min))
                    Spacer(minLength: 8)
                    Text(ThresholdRules.endWord(for: metric, bound: .upper, value: threshold.max))
                }
                .font(.footnote).foregroundStyle(HydroColors.inkSecondary).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityHidden(true)      // sagen die Griffe
            }
        }
    }
}
