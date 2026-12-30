import SwiftUI
import WidgetKit

/// Widget „Meine Kräuter“ (C83, Entwurf A „Lichtung“): Home klein und mittel, Sperrbildschirm rund, rechteckig und einzeilig.
/// Es zeigt nur, was die App zuletzt hinterlassen hat (`WidgetStore`), und fragt das Gerät nie selbst.
@main struct HerbsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetRules.kind, provider: HerbsProvider()) { HerbsWidgetView(face: $0.face) }
            .configurationDisplayName("Meine Kräuter")
            .description("Sieh auf einen Blick, ob es deinen Kräutern gut geht.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            // Himmel und Pflanze reichen bis an den Rand; die Texte halten ihren Abstand selbst.
            .contentMarginsDisabled()
    }
}

nonisolated struct HerbsEntry: TimelineEntry {
    let date: Date
    let face: WidgetFace
}

/// iOS ruft den Anbieter nicht zwingend auf dem Hauptthread, deshalb `nonisolated`.
nonisolated struct HerbsProvider: TimelineProvider {
    func placeholder(in context: Context) -> HerbsEntry { entry(WidgetRules.sample(at: .now), .now) }

    func getSnapshot(in context: Context, completion: @escaping (HerbsEntry) -> Void) {
        let saved = WidgetStore.shared.load()
        completion(entry(context.isPreview ? saved ?? WidgetRules.sample(at: .now) : saved, .now))
    }

    /// Alle künftigen Zustände im Voraus: So wird das Widget nach einer Stunde grau, auch wenn die App nie wieder läuft.
    func getTimeline(in context: Context, completion: @escaping (Timeline<HerbsEntry>) -> Void) {
        let saved = WidgetStore.shared.load()
        completion(Timeline(entries: WidgetRules.moments(saved, now: .now).map { entry(saved, $0) }, policy: .never))
    }

    private func entry(_ snapshot: WidgetSnapshot?, _ date: Date) -> HerbsEntry {
        HerbsEntry(date: date, face: WidgetRules.face(snapshot, at: date))
    }
}

struct HerbsWidgetView: View {
    let face: WidgetFace
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemMedium: MediumWidget(face: face)
        case .accessoryCircular: CircularWidget(face: face)
        case .accessoryRectangular: RectangularWidget(face: face)
        case .accessoryInline:
            ViewThatFits { ForEach(face.inline, id: \.self) { Label($0, systemImage: face.symbol) } }
                .accessibilityLabel(face.spokenAll)
                .containerBackground(.clear, for: .widget)
                .widgetURL(WidgetLink.start.url)
        default: SmallWidget(face: face)
        }
    }
}
