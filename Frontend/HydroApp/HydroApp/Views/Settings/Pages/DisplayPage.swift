import SwiftUI

/// Unterseite „Ansicht“: Entwicklermodus-Schalter, Datenschutz, Designvorschau und (Entwickler) Füllstandsanzeige.
/// Alles gilt nur für diese App (`@AppStorage`).
struct DisplayPage: View {
    @Environment(SettingsModel.self) private var model
    @AppStorage("levelDisplayMode") private var levelMode: LevelDisplayMode = .switchOnly
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(AppMode.noticeShownKey) private var developerNoticeShown = false
    @State private var showDeveloperNotice = false

    var body: some View {
        HerbsForm {
            modeSection
            if appMode == .developer { displaySection }
        }
        .settingsPage(SettingsPage.display.title, model: model)
    }

    /// Schalter für den Entwicklermodus. Beim ersten Einschalten kommt einmalig ein Hinweis.
    private var modeSection: some View {
        Section {
            HerbsToggleRow(isOn: Binding(
                get: { appMode == .developer },
                set: { on in
                    if on && !developerNoticeShown { showDeveloperNotice = true } else { appMode = on ? .developer : .standard }
                })) { Text("Entwicklermodus") }
            NavigationLink("Datenschutz") { PrivacyView() }
            if appMode == .developer {
                NavigationLink("Designvorschau") { DesignGallery() }
            }
        } footer: {
            Text("Für Technikfreunde: zeigt zusätzliche Daten und Funktionen. Die Sicherheitsgrenzen des Geräts bleiben unverändert. Gespeichert nur auf diesem Gerät.")
        }
        .alert("Entwicklermodus einschalten?", isPresented: $showDeveloperNotice) {
            Button("Einschalten") {
                developerNoticeShown = true
                appMode = .developer
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Für Technikfreunde: Falsche Werte können die Pflanzen schädigen.")
        }
    }

    private var displaySection: some View {
        Section {
            Picker("Füllstand anzeigen als", selection: $levelMode) {
                ForEach(LevelDisplayMode.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            HerbsSectionTitle("Anzeige (nur diese App)")
        } footer: {
            Text("Temperaturen werden immer in °C angezeigt, weil das Gerät in °C misst. „OK / Niedrig“ passt, falls der Füllstand nur ein Schaltsensor ist.")
        }
    }
}
