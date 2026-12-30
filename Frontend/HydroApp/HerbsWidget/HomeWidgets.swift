import SwiftUI
import WidgetKit

// Home-Bildschirm. Der Himmel ist der Hintergrund: Getönt und durchsichtig nimmt iOS ihn weg, Pflanze und Text bleiben stehen.

struct SmallWidget: View {
    let face: WidgetFace
    /// Platz für Aussage und Stand; der Rest gehört der Pflanze.
    @ScaledMetric(relativeTo: .headline) private var textHeight: CGFloat = 54
    @ScaledMetric(relativeTo: .caption) private var lineHeight: CGFloat = 15

    /// Hintergrund und Pflanze rechnen mit derselben Höhe, sonst stünde der Topf neben seinem Hügel.
    private func stage(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: max(size.height * 0.36, size.height - textHeight - CGFloat(face.lines.count - 1) * lineHeight))
    }

    var body: some View {
        GeometryReader { geo in
            let stage = stage(geo.size)
            VStack(spacing: 0) {
                StagePlant(mood: face.mood).frame(height: stage.height)
                VStack(spacing: 1) {
                    HeadlineRow(face: face)
                    StandLines(face: face)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .containerBackground(for: .widget) {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    StageSky(mood: face.mood).frame(height: stage(geo.size).height)
                    HerbsColors.paper
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.spokenAll)
        .modifier(DarkWithoutBackground())
        .widgetURL(WidgetLink.start.url)
    }
}

struct MediumWidget: View {
    let face: WidgetFace
    private static let stageShare: CGFloat = 0.45

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                StagePlant(mood: face.mood).frame(width: geo.size.width * Self.stageShare)
                VStack(alignment: .leading, spacing: 2) {
                    VStack(alignment: .leading, spacing: 2) {
                        HeadlineRow(face: face, large: true)
                        StandLines(face: face)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(face.spoken)
                    Spacer(minLength: 6)
                    if !face.values.isEmpty {
                        Link(destination: WidgetLink.values.url) { ValueGrid(face: face) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(face.spokenValues)
                            .accessibilityAddTraits(.isLink)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(for: .widget) {
            GeometryReader { geo in
                StageSky(mood: face.mood)
                    .frame(width: geo.size.width * Self.stageShare)
                    .clipShape(StageEdge())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(HerbsColors.paper)
            }
        }
        .modifier(DarkWithoutBackground())
        .widgetURL(WidgetLink.start.url)
    }
}

/// Rechte Kante der Bühne im mittleren Widget: ein flacher Bogen nach außen.
private struct StageEdge: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        var p = Path()
        let inset = r.width * 0.13
        p.move(to: r.origin)
        p.addLine(to: CGPoint(x: r.maxX - inset, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - inset, y: r.maxY), control: CGPoint(x: r.maxX + inset, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Ohne Hintergrund (StandBy) steht alles auf Schwarz: dann immer die dunklen Farben.
private struct DarkWithoutBackground: ViewModifier {
    @Environment(\.showsWidgetContainerBackground) private var hasBackground
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, hasBackground ? scheme : .dark)
    }
}

private struct StageSky: View {
    let mood: HomeLevel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let look = PlantDrawing.Look(mood, dark: scheme == .dark), paper = HerbsColors.paper
        Canvas { ctx, size in PlantDrawing.drawScene(ctx, .init(size: size, topInset: 0), look, nil, paper) }
    }
}

private struct StagePlant: View {
    let mood: HomeLevel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let look = PlantDrawing.Look(mood, dark: scheme == .dark, mono: mode != .fullColor)
        Canvas { ctx, size in PlantDrawing.drawPlant(ctx, .init(size: size, topInset: 0), look, .still(look), nil, .none) }
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

private struct HeadlineRow: View {
    let face: WidgetFace
    var large = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: large ? 7 : 5) {
            Image(systemName: face.symbol)
                .font(.system(large ? .body : .footnote, weight: .semibold))
                .foregroundStyle(face.level.tint)
                .widgetAccentable()
            Text(face.headline)
                // `weight:` in `Font.system` kommt im Widget nicht an (gesehen in C83), `.weight()` schon.
                .font(.system(large ? .title3 : .callout, design: .serif).weight(.bold))
                .foregroundStyle(HydroColors.ink)
        }
        .lineLimit(!large && typeSize.isAccessibilitySize ? 2 : 1)
        .minimumScaleFactor(0.5)      // größte Schrift: lieber etwas kleiner als abgeschnitten, normal groß bleibt sie immer
    }
}

private struct StandLines: View {
    let face: WidgetFace

    var body: some View {
        ForEach(face.lines, id: \.self) { line in
            Text(line).font(.caption).foregroundStyle(HydroColors.inkSecondary).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

/// Die vier Werte: zwei mal zwei, immer an derselben Stelle.
private struct ValueGrid: View {
    let face: WidgetFace

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: face.values.count, by: 2)), id: \.self) { i in
                GridRow {
                    cell(face.values[i])
                    if i + 1 < face.values.count { cell(face.values[i + 1]) } else { Color.clear.frame(height: 0) }
                }
            }
        }
    }

    private func cell(_ value: WidgetSnapshot.Value) -> some View {
        HStack(spacing: 6) {
            Image(systemName: value.symbol)
                .font(.footnote)
                .foregroundStyle(value.level.tint)
                .frame(width: 18)
                .widgetAccentable()
            Text(value.text)
                .font(.subheadline.weight(value.level == .action || value.level == .notice ? .bold : .medium))
                .foregroundStyle(face.phase == .old ? HydroColors.inkSecondary : HydroColors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension HomeLevel {
    /// Dieselben Ampelfarben wie `StatusBadge` in der App.
    var tint: Color {
        switch self {
        case .good: HydroColors.green
        case .notice: HydroColors.sunText
        case .action: HydroColors.alert
        case .unknown, .settling: HydroColors.inkSecondary
        }
    }
}
