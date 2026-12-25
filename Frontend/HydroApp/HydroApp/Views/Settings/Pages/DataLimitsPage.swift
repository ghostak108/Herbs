import SwiftUI

/// Entwicklermodus, Unterseite „Daten und Grenzwerte“: eine Zeile je Messwert mit der aktuellen Grenze rechts.
/// Messwerte, die das Gerät als nicht verbaut meldet, fehlen (`SettingsMenu.dataMetrics`).
struct DataLimitsPage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            Section {
                ForEach(SettingsMenu.dataMetrics(sensors: app.state?.sensorStatus)) { metric in
                    NavigationLink {
                        MetricLimitsPage(metric: metric)
                            .environment(model)
                    } label: {
                        AdaptiveStack(spacing: 2) {
                            Text(metric.unit.isEmpty ? metric.title : "\(metric.title) (\(metric.unit))")
                            Spacer(minLength: 8)
                            Text(SettingsMenu.limitsSummary(model.thresholdBinding(metric).wrappedValue))
                                .foregroundStyle(HydroColors.inkSecondary)
                        }
                    }
                }
            } header: {
                HerbsIntro(SettingsPage.data.intro)
            }
        }
        .settingsPage(SettingsPage.data.title, model: model)
    }
}
