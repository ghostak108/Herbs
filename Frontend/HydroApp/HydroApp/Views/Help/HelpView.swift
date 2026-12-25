import SwiftUI

/// Seite „Hilfe“ in den Einstellungen: vier Bereiche, Begriffe, Version und eine Suche über alles. Texte: `HelpRules`.
struct HelpView: View {
    @Environment(AppState.self) private var app
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @State private var query = ""

    var body: some View {
        CardPage(intro: SettingsPage.help.intro) {
            if let hits = HelpHits.search(query, developer: appMode == .developer) { results(hits) } else { overview }
        }
        .herbsForm()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(SettingsPage.help.title)
        #if os(iOS)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen, z. B. Pumpe")
        #else
        .searchable(text: $query, prompt: "Suchen, z. B. Pumpe")
        #endif
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)     // auch das Suchfeld, sonst passt kein Wort hinein
    }

    @ViewBuilder private var overview: some View {
        RowCard(items: HelpArea.allCases) { area in
            NavigationLink { HelpAreaView(area: area) } label: { CardRow(title: area.title, symbol: area.symbol, detail: area.detail) }
                .buttonStyle(.plain)
        }
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 4) {
                NavigationLink { GlossaryView() } label: { CardRow(title: "Begriffe erklärt", symbol: "book") }
                    .buttonStyle(.plain)
                Divider()
                versions.padding(.vertical, 10)
            }
            .padding(.vertical, -8)
        }
    }

    @ViewBuilder private func results(_ hits: HelpHits) -> some View {
        if hits.isEmpty {
            HerbsCard(ornament: false) {
                Text("Nichts gefunden. Versuche ein anderes Wort, z. B. Wasser.").fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        if !hits.topics.isEmpty { TopicCard(topics: hits.topics) }
        if !hits.terms.isEmpty {
            HerbsSectionTitle("Begriffe").accessibilityAddTraits(.isHeader)
            ForEach(hits.terms) { GlossaryCard(entry: $0) }
        }
    }

    private var versions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HerbsValueRow("Version der App", value: Self.appVersion)
            HerbsValueRow("Version des Geräts", value: deviceVersion)
            if appMode == .developer, let info = app.deviceInfo {
                HerbsValueRow("Schnittstelle", value: info.apiVersion.formatted())
            }
        }
    }

    private var deviceVersion: String {
        guard let info = app.deviceInfo else { return "noch nicht verbunden" }
        return app.isSimulated ? "\(info.firmwareVersion) (simuliert)" : info.firmwareVersion
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Themen eines Bereichs.
private struct HelpAreaView: View {
    let area: HelpArea

    var body: some View {
        CardPage(intro: "Was tun, wenn …") { TopicCard(topics: area.topics) }
            .herbsForm()
            .navigationTitle(area.title)
    }
}

private struct TopicCard: View {
    let topics: [HelpTopic]

    var body: some View {
        RowCard(items: topics) { topic in
            NavigationLink { HelpTopicView(topic: topic) } label: { CardRow(title: topic.title) }.buttonStyle(.plain)
        }
    }
}

/// Eine Hilfeseite; auch Inhalt des Blatts hinter „Was tun?“.
struct HelpTopicView: View {
    let topic: HelpTopic
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    private struct Step: Identifiable { let id: Int; let text: String }
    private var steps: [Step] {
        topic.steps(developer: appMode == .developer).enumerated().map { Step(id: $0.offset + 1, text: $0.element) }
    }

    var body: some View {
        CardPage {
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 8) {
                    HerbsSectionTitle(topic.title).accessibilityAddTraits(.isHeader)
                    Text(topic.meaning).foregroundStyle(HydroColors.inkSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HerbsSectionTitle("Was tun?").accessibilityAddTraits(.isHeader)
                    ForEach(steps) { step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: "\(step.id).circle.fill").foregroundStyle(HydroColors.brand)
                            Text(step.text).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Schritt \(step.id): \(step.text)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.hydroBody)
        .herbsForm()
        .navigationTitle("Hilfe")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct GlossaryView: View {
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        CardPage {
            ForEach(Glossary.entries(developer: appMode == .developer)) { GlossaryCard(entry: $0) }
        }
        .herbsForm()
        .navigationTitle("Begriffe")
    }
}

private struct GlossaryCard: View {
    let entry: GlossaryEntry

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 6) {
                HerbsSectionTitle(entry.term).accessibilityAddTraits(.isHeader)
                Text(entry.text).foregroundStyle(HydroColors.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension View {
    /// Blatt mit einer Hilfeseite. Liegt über dem Bildschirm, Scrollposition und Tab bleiben.
    func helpSheet(_ topic: Binding<HelpTopic?>) -> some View {
        sheet(item: topic) { item in
            NavigationStack {
                HelpTopicView(topic: item)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { topic.wrappedValue = nil } } }
            }
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 420)
            #endif
        }
    }
}
