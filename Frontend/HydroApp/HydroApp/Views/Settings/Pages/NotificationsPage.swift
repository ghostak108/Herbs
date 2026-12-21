import SwiftUI

/// Unterseite „Benachrichtigen“. Standard: Mitteilungen und je Messwert zwei Schalter mit Reglern („Benachrichtigen, wenn …“).
/// Entwicklermodus: nur die Mitteilungen; die Zahlenfelder der Grenzen liegen unter „Daten und Grenzwerte“.
struct NotificationsPage: View {
    @Environment(SettingsModel.self) private var model
    @Environment(AppState.self) private var app
    @Environment(NotificationCoordinator.self) private var notifications: NotificationCoordinator?
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            if appMode == .developer { developerSection } else { standardSection }
        }
        .settingsPage(SettingsPage.notifications.title, model: model)
    }

    private var developerSection: some View {
        Section {
            if let notifications { NotificationSettingsRows(notifications: notifications) }
        }
    }

    private var standardSection: some View {
        Section {
            if let notifications { NotificationSettingsRows(notifications: notifications) }
            ForEach(SettingsMenu.metricOrder) { metric in
                ThresholdSliderRow(metric: metric, threshold: model.thresholdBinding(metric),
                                   notInstalled: app.state?.sensorStatus[metric] == .notInstalled)
            }
        } header: {
            HerbsSectionTitle("Benachrichtigen, wenn …")
        } footer: {
            Text("Schalter aus = keine Grenze. Wird eine Grenze über- oder unterschritten, löst das Gerät einen Alarm aus. „Mitteilungen“ gilt nur für dieses iPhone und wirkt sofort; erinnert wird alle 30 Minuten, höchstens dreimal, solange die Ursache besteht und Herbs laufen darf.")
        }
    }
}
