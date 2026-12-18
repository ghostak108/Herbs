import SwiftUI

/// Willkommensbildschirm: Titelseite wie die Vorlage, danach vier Funktionsseiten zum Wischen.
/// `onFinish(true)` = „Einrichten“ (zu Einstellungen → Verbindung), `onFinish(false)` = „Später“/„Überspringen“.
struct WelcomeView: View {
    let onFinish: (_ openSettings: Bool) -> Void

    @State private var page = 0
    /// Wischrichtung für den Seitenübergang (vorwärts = neue Seite kommt von rechts).
    @State private var forward = true
    @State private var grown = false
    @State private var breathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            // Kleiner Text bleibt auf dem tiefen Grün (Kontrast), nur die Titelseite zeigt den Verlauf.
            if page == 0 { HerbsBackground() } else { HerbsColors.greenDeep.ignoresSafeArea() }
            Group { if page == 0 { titlePage } else { featurePage(page) } }
                .id(page)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .opacity))
        }
        // Die Button-Leiste liegt außerhalb des Seiteninhalts: auf jeder Seite exakt an derselben Stelle.
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: page)
        .overlay(alignment: .topTrailing) {
            if page > 0 && !WelcomeRules.isLast(page) {
                Button("Überspringen") { onFinish(false) }
                    .font(.callout).foregroundStyle(HerbsColors.cream)
                    .frame(minHeight: 44).padding(.horizontal, 20)
            }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
            if drag.translation.width < -40 { go(1) } else if drag.translation.width > 40 { go(-1) }
        })
        .sensoryFeedback(.selection, trigger: page)
        .onAppear {
            guard !reduceMotion else { grown = true; return }
            withAnimation(.easeOut(duration: 1.1)) { grown = true }
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true).delay(1.2)) { breathing = true }
        }
    }

    private func go(_ step: Int) {
        let target = WelcomeRules.clamped(page + step)
        guard target != page else { return }
        forward = step > 0
        page = target
    }

    // MARK: Feste Leiste (Punkte, Hauptknopf, Zweitknopf)

    /// Alle drei Zeilen sind immer vorhanden (nur unsichtbar), damit sich die Position des Hauptknopfs nie ändert.
    private var bottomBar: some View {
        let last = WelcomeRules.isLast(page)
        return VStack(spacing: 16) {
            dots.opacity(page == 0 ? 0 : 1)
            HerbsButton(title: page == 0 || last ? "Einrichten" : "Weiter") {
                if last { onFinish(true) } else { go(1) }
            }
            .scaleEffect(page == 0 && breathing && !reduceMotion ? 1.025 : 1)
            Button("Später") { onFinish(false) }
                .font(.callout).foregroundStyle(HerbsColors.cream).frame(minHeight: 44)
                .opacity(last ? 1 : 0).disabled(!last).accessibilityHidden(!last)
        }
        .padding(.horizontal, 28).padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    // MARK: Titelseite

    private var titlePage: some View {
        GeometryReader { geo in
        ScrollView {
        VStack(spacing: 28) {
            Spacer()
            HerbsLogo(size: 84)
                .scaleEffect(grown ? 1 : 0.6, anchor: .bottom).opacity(grown ? 1 : 0)
            HerbsWordmark(tagline: WelcomeRules.tagline)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(grown ? 1 : 0).offset(y: grown ? 0 : 10)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.9).delay(0.4), value: grown)
            Spacer()
            if let terms = WelcomeRules.termsLine {
                Text(terms).font(.caption2).foregroundStyle(HerbsColors.cream).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 28).padding(.top, 48)
        .frame(maxWidth: .infinity, minHeight: geo.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: Funktionsseiten

    private func featurePage(_ index: Int) -> some View {
        let content = WelcomeRules.page(at: index)
        return VStack(spacing: 0) {
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    Image(systemName: content?.symbol ?? "leaf")
                        .font(.system(size: typeSize.isAccessibilitySize ? 30 : 44)).foregroundStyle(HerbsColors.cream)
                        .frame(width: typeSize.isAccessibilitySize ? 72 : 104, height: typeSize.isAccessibilitySize ? 72 : 104)
                        .background(Circle().strokeBorder(HerbsColors.cream.opacity(0.5), lineWidth: 1.2))
                        .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : page)
                        .accessibilityHidden(true)
                        .staggeredAppear(index: 0)
                    Text(content?.title ?? "").font(.herbsTitle).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .staggeredAppear(index: 1)
                    Text(content?.text ?? "").font(.body).multilineTextAlignment(.center)
                        .staggeredAppear(index: 2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(HerbsColors.cream)
                .padding(.horizontal, 28).padding(.vertical, 48)
                .frame(maxWidth: 520, minHeight: geo.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// Eigene Punktanzeige (Seite 1...4; die Titelseite zählt nicht mit).
    private var dots: some View {
        HStack(spacing: 10) {
            ForEach(1..<WelcomeRules.pageCount, id: \.self) { i in
                Capsule().fill(HerbsColors.cream.opacity(i == page ? 1 : 0.35))
                    .frame(width: i == page ? 22 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: page)
        .accessibilityElement().accessibilityLabel("Seite \(page) von \(WelcomeRules.pages.count)")
    }
}

#Preview("Willkommen") { WelcomeView { _ in } }
