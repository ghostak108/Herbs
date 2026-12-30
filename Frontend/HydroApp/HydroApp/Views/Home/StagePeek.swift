import SwiftUI

/// Karte, die unten auf der Bühne hervorschaut (C61, Skizze C): Ringe mit den wichtigsten Werten. Tippen oder Hochziehen öffnet die Werte.
/// Kann die App selbst helfen, liegt der grüne Knopf an derselben Stelle und die Ringe werden zu ihren Ampelzeichen.
///
/// Sie ist kein Fenster über der Seite, sondern Seiteninhalt: Ihre Fläche (`StageSheet`) reicht als Hintergrund bis unter die Werte. Hochziehen
/// ist deshalb gewöhnliches Scrollen, es bleibt bei dem einen Einrast-Mechanismus im `StageScroller`.
struct StagePeek: View {
    let values: [PeekValue]
    let action: HomeAction?
    let isSending: Bool
    /// Bedienungshilfen-Schrift: Knopf und Ringe untereinander.
    let stacked: Bool
    let bottomInset: CGFloat
    /// Höhe der Werte darunter, so weit reicht die Fläche.
    let valuesHeight: CGFloat
    let offset: StageOffset
    let navigator: StageNavigator
    let run: (HomeAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Bleibt stehen, während der grüne Knopf ausblendet.
    @State private var last: HomeAction?

    private var active: Bool { action != nil }
    /// Abstand zum Bildschirmrand: Rand der Karte plus Luft darin.
    private static let inner: CGFloat = 24
    /// Mit „Transparenz reduzieren“ legt iOS hinter die Tab-Leiste eine deckende Fläche, die etwa 10 pt über sie hinausragt (gemessen in C77).
    private var barVeil: CGFloat { reduceTransparency ? 14 : 0 }

    var body: some View {
        Group {
            if stacked {
                VStack(spacing: 0) {
                    if let action { primary(action).padding(.horizontal, Self.inner).padding(.top, 20) }
                    rings
                }
            } else {
                // Beide Fassungen sind immer da, nur die Deckkraft wechselt: gleiche Höhe, nichts verrutscht.
                ZStack {
                    rings
                        .scaleEffect(active && !reduceMotion ? 0.7 : 1, anchor: .trailing)
                        .modifier(ShownOnly(visible: !active))
                    if let shown = action ?? last {
                        HStack(spacing: 10) {
                            primary(shown)
                            signs
                        }
                        .padding(.horizontal, Self.inner).padding(.top, 14)
                        .scaleEffect(active || reduceMotion ? 1 : 0.94, anchor: .leading)
                        .modifier(ShownOnly(visible: active))
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.12), value: active)
            }
        }
        .staggeredAppear(index: 1)
        .overlay(alignment: .top) { SheetGrip().padding(.top, 6) }
        .padding(.bottom, bottomInset + 6 + barVeil)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background { StageSheet(offset: offset, below: valuesHeight) }
        .onChange(of: action, initial: true) { _, new in if let new { last = new } }
    }

    private func open() { navigator.go?(true) }

    // MARK: Ringe

    private var rings: some View {
        Button(action: open) {
            RingRow(values: values, stacked: stacked).equatable()
            .padding(.top, 17).padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PeekPress())
        .modifier(OpensValues(values: values, open: open))
    }

    // MARK: Etwas zu tun

    private func primary(_ action: HomeAction) -> some View {
        Button { run(action) } label: {
            HStack(spacing: 10) {
                // Wartet das Gerät noch, dreht sich hier der Kreisel; das Symbol hält den Platz.
                Image(systemName: symbol(action))
                    .opacity(isSending ? 0 : 1)
                    .overlay { if isSending { ProgressView().tint(HydroColors.onAccent) } }
                    .accessibilityHidden(true)
                Text(action.title).multilineTextAlignment(.center)
            }
        }
        .buttonStyle(PillButtonStyle())
        .disabled(isSending)
    }

    private func symbol(_ action: HomeAction) -> String {
        switch action {
        case .resumePump: "play.fill"
        case .choosePlan: "calendar"
        case .blockHelp, .alarmHelp: "questionmark.circle"
        }
    }

    /// Je Wert sein Zustandszeichen, nie nur Farbe.
    private var signs: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                ForEach(values) { Image(systemName: badgeLevel($0.level).symbol).foregroundStyle(badgeLevel($0.level).color) }
            }
            .font(.footnote.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)     // Ausnahme 200 %: nur Zeichen, und bei Bedienungshilfen-Schrift nicht zu sehen
            .fixedSize()
            .frame(minWidth: 84, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PeekPress())
        .modifier(OpensValues(values: values, open: open))
    }
}

/// Gleiche Ansage für Ringe und Zeichen: Die Namen stehen nicht auf der Karte, VoiceOver nennt sie deshalb immer mit.
private struct OpensValues: ViewModifier {
    let values: [PeekValue]
    let open: () -> Void
    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }      // `ignore` nimmt dem Knopf am Mac seine Aktion, VoiceOver löste nichts aus (C51)
            .accessibilityLabel("Werte ansehen")
            .accessibilityValue(values.map { "\($0.title): \($0.text)" }.joined(separator: ", "))
            .accessibilityHint("Springt zu den Messwerten")
            .accessibilityInputLabels(["Werte ansehen", "Alle Werte", "Werte"])
    }
}

/// Leiser Druck: Die Karte selbst bleibt stehen, nur ihr Inhalt gibt nach.
private struct PeekPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// Erst geht der alte Inhalt, dann kommt der neue: Überblendet schienen die Ringe durch den Knopf.
private struct ShownOnly: ViewModifier {
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .animation(reduceMotion ? nil : visible ? .easeOut(duration: 0.25).delay(0.12) : .easeOut(duration: 0.1)) { $0.opacity(visible ? 1 : 0) }
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}

/// Griff einer Karte zum Ziehen, auf der Bühne und oben in den Werten.
struct SheetGrip: View {
    var body: some View {
        Capsule().fill(HydroColors.inkSecondary.opacity(0.45)).frame(width: 38, height: 5).accessibilityHidden(true)
    }
}

/// Fläche der Karte: auf der Bühne mit schmalem Rand, hochgezogen das ganze Blatt. Eigene View, damit nur sie die Scrollposition liest.
private struct StageSheet: View {
    let offset: StageOffset
    let below: CGFloat

    @Environment(\.colorScheme) private var scheme
    private static let margin: CGFloat = 10
    /// Weiter als der Inhalt, damit beim Gummiband unten kein Papier hervorkommt.
    private static let overscroll: CGFloat = 600

    var body: some View {
        /// 1 = Karte auf der Bühne, 0 = ganzes Blatt.
        let inset = min(1, max(0, 1 - offset.y / 240))
        let shape = UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
        shape.fill(HydroColors.card)
            .overlay(shape.strokeBorder(HydroColors.edge).opacity(inset))      // am Bildschirmrand bliebe sonst eine Linie stehen
            .shadow(color: scheme == .light ? .black.opacity(0.1) : .clear, radius: 10, y: -2)
            .padding(.horizontal, Self.margin * inset)
            .padding(.bottom, -(below + Self.overscroll))
            .accessibilityHidden(true)
    }
}

/// Die Ringe mit ihrem Wort. `Equatable`: Das Gerät meldet sich alle paar Sekunden, meist ohne sichtbare Änderung; dann bleibt die Reihe stehen.
private struct RingRow: View, Equatable {
    let values: [PeekValue]
    let stacked: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Die Ringe füllen sich einmal beim ersten Erscheinen.
    @State private var filled = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.values == b.values && a.stacked == b.stacked }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if values.isEmpty { Text("Werte ansehen").font(.hydroBody).foregroundStyle(HydroColors.ink).frame(maxWidth: .infinity, minHeight: 72) }
            ForEach(Array(values.enumerated()), id: \.element.id) { index, value in
                VStack(spacing: 1) {
                    StatusRing(value: value, filled: filled || reduceMotion)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.9).delay(0.25 + 0.08 * Double(index)), value: filled)
                    Text(value.text)
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(value.level == .good ? HydroColors.ink : badgeLevel(value.level).color)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                }
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity)
                // Nur ein neues Wort oder ein neuer Zustand gleitet. Kleine Schwankungen der Füllung rücken still nach, sonst liefe fast immer
                // eine Animation (gemessen in C61: etwa 1 Prozentpunkt CPU).
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: value.text)
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: value.level)
            }
        }
        .dynamicTypeSize(...(stacked ? DynamicTypeSize.accessibility2 : .xxxLarge))     // Ausnahme 200 %: `stacked` gilt ab der ersten Bedienungshilfen-Stufe
        .onAppear { filled = true }
    }
}

/// Ring eines Werts: Spur, darauf zart der gute Bereich aus den Grenzen des Geräts, kräftig der Wert selbst. Nur Bild, das Wort steht darunter.
private struct StatusRing: View {
    let value: PeekValue
    let filled: Bool
    @ScaledMetric(relativeTo: .subheadline) private var scaled: CGFloat = 50
    /// Gedeckelt: Bei größter Schrift soll das Wort darunter noch über der Tab-Leiste stehen.
    private var size: CGFloat { min(scaled, 56) }

    var body: some View {
        let tint = badgeLevel(value.level).color
        Gauge(value: value.fill ?? 0) {
            Text(value.title)
        } currentValueLabel: {
            Image(systemName: value.symbol).foregroundStyle(value.level == .good ? HydroColors.ink : tint)
        }
        .gaugeStyle(RingGaugeStyle(size: size, tint: tint, filled: filled, hasValue: value.fill != nil,
                                   band: value.bandLo.flatMap { lo in value.bandHi.map { lo...max(lo, $0) } },
                                   // Ein alter Stand zeigt nirgends Grün.
                                   bandTint: value.level == .unknown ? HydroColors.inkSecondary : HydroColors.green))
        .accessibilityHidden(true)
    }
}

/// Offener Ring (270°), unten offen wie ein Zeigerinstrument.
private struct RingGaugeStyle: GaugeStyle {
    let size: CGFloat
    let tint: Color
    let filled: Bool
    let hasValue: Bool
    let band: ClosedRange<Double>?
    let bandTint: Color

    func makeBody(configuration: Configuration) -> some View {
        let line = size * 0.095
        ZStack {
            arc(0, 1).stroke(HydroColors.inkSecondary.opacity(0.22), style: .init(lineWidth: line, lineCap: .round))
            if let band {
                arc(band.lowerBound, band.upperBound).stroke(bandTint.opacity(0.3), style: .init(lineWidth: line))
            }
            if hasValue {
                // Ein leerer Ring behält einen Punkt am Anfang: „leer“ sieht anders aus als „keine Messung“.
                arc(0, filled ? max(configuration.value, 0.002) : 0.002).stroke(tint, style: .init(lineWidth: line, lineCap: .round))
            }
        }
        .rotationEffect(.degrees(135))
        .padding(line / 2)
        .overlay { configuration.currentValueLabel.font(.system(size: size * 0.36, weight: .semibold)) }
        .frame(width: size, height: size)
    }

    private func arc(_ from: Double, _ to: Double) -> some Shape { Circle().trim(from: from * 0.75, to: to * 0.75) }
}
