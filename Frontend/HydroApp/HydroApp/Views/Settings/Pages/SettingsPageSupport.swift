import SwiftUI

// Gemeinsame Bausteine aller Einstellungsseiten (N1): ein Entwurf (`SettingsModel` aus der Environment), die Leiste
// „ungesichert / Sichern / Verwerfen“ unten, Rückmeldung als Overlay und die Hinweise zu Konflikt und Fehlern.

extension SettingsModel {
    /// Bindung auf ein Feld des Entwurfs.
    func binding<T>(_ keyPath: WritableKeyPath<DeviceSettings, T>, fallback: T) -> Binding<T> {
        Binding(get: { self.draft?[keyPath: keyPath] ?? fallback },
                set: { self.draft?[keyPath: keyPath] = $0 })
    }

    /// Bindung auf die Grenzen eines Messwerts.
    func thresholdBinding(_ metric: Metric) -> Binding<Threshold> {
        Binding(get: { self.draft?.thresholds[metric] ?? Threshold() },
                set: { self.draft?.thresholds[metric] = $0 })
    }
}

extension View {
    /// Rahmen jeder Einstellungsseite. Die Leiste liegt unten als `safeAreaInset`: Ein Abschnitt über den Reglern
    /// würde beim ersten Antippen von − oder + alles nach unten schieben (Sprung), die Leiste unten nicht.
    func settingsPage(_ title: String, model: SettingsModel, fadeIn: Bool = true) -> some View {
        herbsForm()
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.hasChanges && model.conflict == nil { SettingsChangesBar(model: model) }
            }
            .animation(.smooth(duration: 0.3), value: model.hasChanges)
            .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { FeedbackBanner(feedback: $0) { model.dismissFeedback() } }
            .navigationTitle(title)
            .modifier(OptionalFadeIn(enabled: fadeIn))
    }
}

private struct OptionalFadeIn: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled { content.fadeInOnAppear() } else { content }
    }
}

struct SettingsChangesBar: View {
    let model: SettingsModel

    var body: some View {
        HStack(spacing: 12) {
            Label("\(model.changes.count) ungesichert", systemImage: "pencil.circle")
                .font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button("Verwerfen", role: .destructive) { model.discard() }
                .buttonStyle(.bordered).disabled(model.isSaving)
            Button { Task { await model.save() } } label: { Text("Sichern").foregroundStyle(HydroColors.onAccent) }
                .buttonStyle(.borderedProminent).disabled(!model.canSave)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Konflikt, Fehler und Hinweise zum Gerätestand; erscheint oben auf jeder Seite mit Geräteeinstellungen.
struct SettingsStatusSection: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        let showsAnything = model.conflict != nil || !model.issues.isEmpty
            || model.deviceChangedMeanwhile || app.settingsFromCache
        if showsAnything {
            Section {
                if let conflict = model.conflict { conflictView(conflict) }
                if app.settingsFromCache {
                    Label("Gespeicherter Stand aus dem Zwischenspeicher. Das Gerät hat ihn noch nicht bestätigt.", systemImage: "externaldrive")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if model.deviceChangedMeanwhile && model.conflict == nil {
                    Label("Das Gerät hat die Einstellungen geändert. Beim Sichern werden beide Stände abgeglichen.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.callout).foregroundStyle(.orange)
                }
                ForEach(model.issues) { issue in
                    Label(issue.text, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.red)
                }
            }
        }
    }

    private func conflictView(_ conflict: SettingsConflict) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Einstellungen am Gerät zwischenzeitlich geändert", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.headline).foregroundStyle(.orange)
            Text("Dein Stand beruhte auf einer älteren Revision. Gesichert wurde nichts. Deine Änderungen: \(conflict.summary).")
                .font(.callout)
            Button { model.reapplyMyChanges() } label: { Text("Meine Änderungen erneut anwenden").foregroundStyle(HydroColors.onAccent) }
                .buttonStyle(.borderedProminent)
            Button("Gerätestand übernehmen (Änderungen verwerfen)", role: .destructive) { model.takeDeviceVersion() }
                .buttonStyle(.bordered)
        }
    }
}

/// Ziel einer Zeile der Hauptliste. Der Entwurf wird ausdrücklich mitgegeben: Ein per `NavigationLink` geöffnetes Ziel
/// erbt Environment-Werte vom Stack, nicht von der Zeile (sonst stürzt `@Environment(SettingsModel.self)` ab).
struct SettingsPageDestination: View {
    let page: SettingsPage
    let model: SettingsModel

    var body: some View {
        destination.environment(model)
    }

    @ViewBuilder private var destination: some View {
        switch page {
        case .connection: ConnectionPage()
        case .device: DevicePage()
        case .fertilizer: FertilizerPage()
        case .notifications: NotificationsPage()
        case .data: DataLimitsPage()
        case .dosing: DosingPage()
        case .schedules: SchedulesPage()
        case .display: DisplayPage()
        }
    }
}
