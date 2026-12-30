import SwiftUI
import WidgetKit

// Sperrbildschirm: einfarbig. Den Zustand tragen Haltung der Pflanze, Zeichen und Wort.

/// Rund: Die Pflanze steht oder lässt die Blätter hängen, darunter das Zeichen.
struct CircularWidget: View {
    let face: WidgetFace

    private var hangs: Bool { face.phase == .fresh && (face.mood == .notice || face.mood == .action) }
    /// Ohne Text bleibt nur das Zeichen: Ein simuliertes Gerät bekommt deshalb ein eigenes.
    private var mark: String {
        if face.isSimulated { return "wand.and.stars" }
        return switch face.symbol {
        case "checkmark.circle.fill": "checkmark"
        case "exclamationmark.circle.fill", "exclamationmark.triangle.fill": "exclamationmark"
        case "clock.fill": "clock"
        default: "ellipsis"
        }
    }

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                HerbsLogoShape(sway: hangs ? -48 : 0)
                    .stroke(style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 24, height: 26)
                Image(systemName: mark).font(.system(size: 11, weight: .heavy)).frame(height: 12)
            }
            .padding(.bottom, 2)
            .opacity(face.phase == .fresh ? 1 : 0.6)
            .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.spokenAll)
        .containerBackground(.clear, for: .widget)
        .widgetURL(WidgetLink.start.url)
    }
}

struct RectangularWidget: View {
    let face: WidgetFace

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: face.symbol)
                Text(face.headline)
            }
            .font(.headline)
            .widgetAccentable()
            if !face.detail.isEmpty { Text(face.detail).font(.subheadline) }
            if !face.stand.isEmpty { Text(face.stand).font(.subheadline).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .opacity(face.phase == .fresh ? 1 : 0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.spokenAll)
        .containerBackground(.clear, for: .widget)
        .widgetURL(WidgetLink.start.url)
    }
}
