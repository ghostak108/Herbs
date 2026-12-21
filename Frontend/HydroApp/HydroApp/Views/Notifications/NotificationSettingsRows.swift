import SwiftUI

/// Zeilen der Karte „Benachrichtigen, wenn …“ für Mitteilungen auf diesem iPhone (Q6b): Hauptschalter, je Art
/// ein Schalter, Offline-Schwelle. Die Zeilen stehen immer da (bei „aus“ nur ausgegraut), damit Schalten nie das
/// Layout verschiebt. Ist die Erlaubnis verweigert, zeigt eine Hinweiszeile den Weg in die iOS-Einstellungen.
struct NotificationSettingsRows: View {
    let notifications: NotificationCoordinator
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let prefs = notifications.prefs
        Group {
            HerbsToggleRow(isOn: Binding(
                get: { prefs.enabled },
                set: { on in Task { _ = await notifications.setEnabled(on) } })) {
                Text("Mitteilungen auf diesem iPhone")
            }
            if notifications.authorization == .denied { deniedHint }
            kindRow("Alarm bei Grenzwerten", .alarm)
            kindRow("Tank leer", .tankEmpty)
            kindRow("Düngen pausiert", .dosingBlocked)
            kindRow("Herbs nicht erreichbar", .deviceOffline)
            offlineStepper
        }
        .task { await notifications.refreshAuthorization() }
        // Zurück aus den iOS-Einstellungen: Erlaubnis neu lesen.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await notifications.refreshAuthorization() } }
        }
    }

    private func kindRow(_ title: String, _ kind: NotificationKind) -> some View {
        HerbsToggleRow(isOn: Binding(
            get: { notifications.prefs.kinds.contains(kind) },
            set: { on in notifications.update { if on { $0.kinds.insert(kind) } else { $0.kinds.remove(kind) } } })) {
            Text(title)
        }
        .disabled(!notifications.prefs.enabled)
    }

    private var offlineStepper: some View {
        let choices = NotificationRules.offlineMinuteChoices
        let index = Binding(
            get: { choices.firstIndex(of: notifications.prefs.offlineMinutes) ?? 0 },
            set: { i in notifications.update { $0.offlineMinutes = choices[min(max(i, 0), choices.count - 1)] } })
        return Stepper(value: index, in: 0...(choices.count - 1)) {
            AdaptiveStack(spacing: 4) {
                Text("Offline nach")
                Spacer(minLength: 8)
                Text("\(notifications.prefs.offlineMinutes) Min.").foregroundStyle(.secondary)
            }
        }
        .disabled(!notifications.prefs.enabled || !notifications.prefs.kinds.contains(.deviceOffline))
    }

    private var deniedHint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mitteilungen sind in iOS ausgeschaltet. Herbs funktioniert ohne sie ganz normal; erlauben kannst du sie in den iOS-Einstellungen.")
                .font(.footnote).foregroundStyle(.secondary)
            #if os(iOS)
            Button("iOS-Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            #endif
        }
    }
}
