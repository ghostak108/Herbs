import SwiftUI

/// Ein Knopf der geführten Abläufe als Daten. So bleibt es über alle Schritte derselbe Knopf: Er federt nach dem Tippen zu Ende
/// und färbt weich um, statt mit jedem Schritt neu zu entstehen.
struct WizardButton {
    let title: String
    var symbol: String?
    var kind = PillButtonStyle.Kind.primary
    var enabled = true
    let action: () -> Void
}

/// Gemeinsamer Rahmen von Einrichtung und Kalibrierung (C55): oben ein Bild, das unter die Titelleiste läuft, darunter Fortschritt,
/// Aussage und Eingaben, unten zwei feste Plätze für Knöpfe. Nur der Text scrollt; Bild und Knöpfe bleiben stehen.
/// Mit offener Tastatur wird das Bild klein, und „Fertig“ steht in einer eigenen Zeile, damit es keinen Knopf verdeckt
/// (die Ansicht setzt dazu `hasKeyboardRow`).
struct WizardPage<Page: Equatable, Stage: View, Content: View>: View {
    let title: String
    let step: Int
    let count: Int
    /// Was gerade zu sehen ist. Wechselt es, beginnt der Text wieder oben.
    let page: Page
    /// Fehler am Ende des Inhalts: rollt ins Bild und wird angesagt, sonst bleibt er bei großer Schrift unbemerkt.
    var problem: String?
    /// Viel Text oder Eingaben: kleineres Bild.
    var compactStage = false
    let primary: WizardButton
    /// `nil` = Platz bleibt frei, damit der Hauptknopf nie springt.
    let secondary: WizardButton?
    /// Bekommt die Höhe von Statusleiste und Titelzeile.
    @ViewBuilder let stage: (CGFloat) -> Stage
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var keyboardUp = false
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            VStack(spacing: 0) {
                stage(top).frame(height: top + stageHeight(geo.size.height)).clipped()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        progress
                        content
                    }
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollPosition($position)
                .onChange(of: page) { position.scrollTo(edge: .top) }
                .onChange(of: problem) { _, new in
                    guard let new else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { position.scrollTo(edge: .bottom) }
                    AccessibilityNotification.Announcement(new).post()
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: compactStage)
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: keyboardUp)
        }
        .background(HerbsColors.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        // Die durchsichtige Leiste vergisst die Titelschrift aus `HerbsNavigationBar`, deshalb hier noch einmal in Serifen.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(.herbsCardTitle).foregroundStyle(HydroColors.ink).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        #endif
        .tracksKeyboard($keyboardUp)
        .tint(HydroColors.brand)
    }

    private func stageHeight(_ available: CGFloat) -> CGFloat {
        if keyboardUp { return typeSize.isAccessibilitySize ? 0 : 64 }
        if typeSize.isAccessibilitySize || compactStage { return 120 }
        return min(max(available * 0.42, 120), 340)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Schritt \(step) von \(count)")
                .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .contentTransition(.numericText())
            ProgressView(value: Double(step), total: Double(count))
                .tint(HydroColors.brand).accessibilityHidden(true)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: step)
    }

    // MARK: Knöpfe

    /// Größte Schrift mit Tastatur: Neben ihr ist nur Platz für das Feld und „Fertig“.
    private var showsButtons: Bool { !(keyboardUp && typeSize.isAccessibilitySize) }

    private var bar: some View {
        VStack(spacing: 10) {
            if showsButtons {
                button(primary)
                if !keyboardUp {
                    button(secondary ?? WizardButton(title: "Zurück", kind: .secondary) {})
                        .opacity(secondary == nil ? 0 : 1).disabled(secondary == nil).accessibilityHidden(secondary == nil)
                }
            }
            #if os(iOS)
            if keyboardUp {
                KeyboardDoneButton().frame(maxWidth: .infinity, alignment: .trailing)
            }
            #endif
        }
        // Feste Leiste: bei größter Schrift nicht über die Hälfte des Bildschirms (der Text scrollt, die Leiste nicht).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, keyboardUp ? 0 : 12)
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .background(HerbsColors.paper)
    }

    private func button(_ item: WizardButton) -> some View {
        Button(action: item.action) {
            HStack(spacing: 8) {
                if let symbol = item.symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(item.title)
            }
        }
        .buttonStyle(PillButtonStyle(kind: item.kind))
        .disabled(!item.enabled)
    }
}

/// Ein Schritt im Ablauf: Aussage in Serifen, darunter der Rest. Wechselt mit `swap`, die Texte liegen nie übereinander.
struct WizardStep<Content: View>: View {
    let title: String
    var text: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.herbsHero).foregroundStyle(HydroColors.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            content
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)     // Fließtext nie größer als die Aussage
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension WizardStep where Content == EmptyView {
    init(title: String, text: String?) { self.init(title: title, text: text) { EmptyView() } }
}
