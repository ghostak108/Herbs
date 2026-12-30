import SwiftUI

// Gemeinsame Bausteine aller Einstellungsseiten (N1): ein Entwurf (`SettingsModel` aus der Environment), die Leiste
// „ungesichert / Sichern / Verwerfen“ unten, Rückmeldung als Overlay und die Hinweise zum Gerätestand.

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
        modifier(SettingsPageFrame(title: title, model: model, fadeIn: fadeIn))
    }
}

private struct SettingsPageFrame: ViewModifier {
    let title: String
    let model: SettingsModel
    let fadeIn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyboardUp = false

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Bei den größten Schriften ist neben der Tastatur nur Platz für das Feld und „Fertig“; danach kommt die Leiste.
    private var showsBar: Bool { (model.hasChanges || model.conflict != nil) && !(keyboardUp && typeSize.isAccessibilitySize) }

    func body(content: Content) -> some View {
        content
            .environment(\.hasKeyboardRow, true)
            .herbsForm()
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Eine Fläche für beides: „Fertig“ steht direkt über der Tastatur und verdeckt „Sichern“ nie.
                if showsBar || keyboardUp {
                    VStack(spacing: 0) {
                        if showsBar { SettingsChangesBar(model: model) }
                        #if os(iOS)
                        if keyboardUp {
                            KeyboardDoneButton().tint(HydroColors.brand)
                                .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20)
                                .transition(.identity)
                        }
                        #endif
                    }
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                            .fill(HydroColors.card).shadow(color: .black.opacity(0.08), radius: 10, y: -2)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    .geometryGroup()      // bewegt sich als Ganzes, sonst laufen Knopffläche und Beschriftung auseinander
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: showsBar)
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: keyboardUp)
            .tracksKeyboard($keyboardUp)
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

/// Kartenseite der Einstellungen (C63): Seitensatz wie in Pflege und Verlauf, Hinweise zum Gerätestand, dann die Karten.
/// Seiten mit Zahlenfeldern des Entwicklermodus bleiben bei `HerbsForm`.
struct SettingsCards<Content: View>: View {
    let intro: String?
    @ViewBuilder let content: Content

    var body: some View {
        CardPage(intro: intro) {
            SettingsStatusCard()
            content
        }
    }
}

/// Erklärung unter einer Karte.
struct SettingsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(HydroColors.inkSecondary)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 18)
    }
}

/// Leiste unten: ein Satz, darunter zwei Pillen; bei den größten Schriften stehen sie untereinander. Auch was dem Sichern im Weg steht
/// (Fehler, Konflikt), steht hier: Oben auf der Seite schöbe es alles nach unten.
struct SettingsChangesBar: View {
    let model: SettingsModel
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    /// Letzte Anzahl über null: Beim Hinausgleiten stünde sonst kurz „0 Änderungen“ da.
    @State private var count = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let conflict = model.conflict { conflictText(conflict) } else { changesText }
            AdaptiveStack(spacing: 10) {
                if model.conflict != nil {
                    Button("Vom Gerät übernehmen") { model.takeDeviceVersion() }
                        .buttonStyle(PillButtonStyle(kind: .soft))
                    Button("Meine behalten") { model.reapplyMyChanges() }
                        .buttonStyle(PillButtonStyle())
                } else {
                    Button("Verwerfen") { model.discard() }
                        .buttonStyle(PillButtonStyle(kind: .soft)).disabled(model.isSaving)
                    Button("Sichern") { Task { await model.save(developer: appMode == .developer) } }
                        .buttonStyle(PillButtonStyle()).disabled(!model.canSave)
                }
            }
        }
        .onChange(of: model.changes.count, initial: true) { _, new in if new > 0 { count = new } }
        // Die Leiste liegt über dem Inhalt, mehr als 200 % nähme ihm den Platz. Mit offener Tastatur ist sie bei diesen Schriften weg.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: 720)
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var changesText: some View {
        Group {
            if let issue = model.issues.first {
                Label(issue.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(HydroColors.alert)
            } else {
                Text(count == 1 ? "1 Änderung noch nicht gesichert" : "\(count) Änderungen noch nicht gesichert")
                    .foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .font(.subheadline)
        .padding(.leading, 6)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func conflictText(_ conflict: SettingsConflict) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Am Gerät wurde inzwischen etwas geändert.", systemImage: "arrow.triangle.2.circlepath")
                .font(.hydroLabel).foregroundStyle(HydroColors.sunText)
            Text("Es wurde noch nichts gesichert. Deine Änderungen: \(conflict.summary(developer: appMode == .developer)).")
                .font(.subheadline).foregroundStyle(HydroColors.inkSecondary).lineLimit(5)
        }
        .padding(.leading, 6)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Hinweise zum Gerätestand oben auf den Kartenseiten.
struct SettingsStatusCard: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        if SettingsNotes.isNeeded(app: app, model: model) {
            HerbsCard(ornament: false) { VStack(alignment: .leading, spacing: 10) { SettingsNotes() } }
        }
    }
}

/// Dasselbe als Abschnitt der Formulare im Entwicklermodus.
struct SettingsStatusSection: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        if SettingsNotes.isNeeded(app: app, model: model) { Section { SettingsNotes() } }
    }
}

private struct SettingsNotes: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    static func isNeeded(app: AppState, model: SettingsModel) -> Bool {
        app.settingsFromCache || (model.deviceChangedMeanwhile && model.conflict == nil)
    }

    var body: some View {
        if app.settingsFromCache {
            note("Das ist der letzte bekannte Stand. Dein Herbs hat ihn noch nicht bestätigt.", "clock", HydroColors.inkSecondary)
        }
        if model.deviceChangedMeanwhile && model.conflict == nil {
            note("Die Einstellungen wurden an anderer Stelle geändert. Beim Sichern werden beide Stände abgeglichen.",
                 "arrow.triangle.2.circlepath", HydroColors.sunText)
        }
    }

    private func note(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol).font(.callout).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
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
        case .device: DevicePage()
        case .herbs: HerbsPage()
        case .notifications: NotificationsPage()
        case .limits: LimitsPage()
        case .data: DataLimitsPage()
        case .dosing: DosingPage()
        case .schedules: SchedulesPage()
        case .display: DisplayPage()
        case .help: HelpView()
        }
    }
}
