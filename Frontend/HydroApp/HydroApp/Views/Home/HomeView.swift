import SwiftUI

/// Einfaches Startbild („Meine Kräuter“) für den Standardmodus: eine Hauptaussage in einem Satz, darunter
/// wenige Karten in Klartext. Die Logik steckt in `HomeRules` (dort getestet); hier wird nur dargestellt.
struct HomeView: View {
    @Environment(AppState.self) private var app

    @ScaledMetric(relativeTo: .body) private var cardMinWidth: CGFloat = 260
    @State private var stageOffset = StageOffset()
    @State private var navigator = StageNavigator()

    var body: some View {
        Group {
            if let state = app.state {
                content(HomeRules.summary(state: state, thresholds: app.settings?.thresholds,
                                          data: app.dataStatus, phGuard: app.settings?.phGuard),
                        state: state)
            } else {
                NoConnectionView()
            }
        }
        .background(HerbsColors.paper)
        #if os(iOS)
        // Die Bühne läuft bis unter die Leiste: kein großer Titel, Leiste ohne eigene Fläche.
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        #if DEBUG
        .toolbar { ToolbarItem(placement: .automatic) { DebugFaultMenu() } }
        #endif
    }

    /// Platz, um den das Kärtchen den unteren Rand der Bühne überlappt.
    private static let cardOverlap: CGFloat = 36

    private func content(_ summary: HomeSummary, state: DeviceState) -> some View {
        // Zwei „Seiten“ wie bei einem Reel: Seite 1 = Bühne mit Aussage (genau eine Bildschirmhöhe), Seite 2 = Werte.
        // Ein Wisch rastet auf die andere Seite ein (`StagePaging`); innerhalb der Werte scrollt es frei.
        GeometryReader { geo in
        let top = geo.safeAreaInsets.top, bottom = geo.safeAreaInsets.bottom
        let page = geo.size.height + top + bottom
        #if os(iOS)
        // iOS: UIKit-Scroll-Container mit einem einzigen Einrast-Mechanismus (`StageScroller`).
        StageScroller(pageHeight: page, offset: stageOffset, navigator: navigator) {
            pageContent(summary, state: state, top: top, bottom: bottom, page: page).environment(app)
        }
        .ignoresSafeArea()
        .modifier(StatusBarVeil(pageHeight: page, solid: top, model: stageOffset))
        #else
        ScrollView { pageContent(summary, state: state, top: top, bottom: bottom, page: page) }
            .scrollTargetBehavior(StagePaging(pageHeight: page))
            .ignoresSafeArea()
            .modifier(NoTopEdgeEffect())
            .modifier(StatusBarVeil(pageHeight: page, solid: top))
        #endif
        }
    }

    private func pageContent(_ summary: HomeSummary, state: DeviceState, top: CGFloat, bottom: CGFloat, page: CGFloat) -> some View {
        VStack(spacing: 0) {
                hero(summary, topInset: top, bottomInset: bottom).frame(height: page)

                VStack(spacing: 16) {
                    StageLink(title: "Zur Bühne", symbol: "chevron.compact.up", toValues: false, navigator: navigator)
                    // Weitere Alarme ohne eigene Karte (z. B. Speicherkarte); alles andere steht in seiner Karte.
                    ForEach(Array(summary.items.dropFirst().filter { $0.cardID == nil }.enumerated()), id: \.offset) { _, item in
                        HerbsCard(ornament: false) {
                            VStack(alignment: .leading, spacing: 8) {
                                StatusBadge(badgeLevel(item.level), item.headline)
                                if let hint = item.hint { Text(hint).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                            }
                        }
                    }

                    // Nur bei gesperrter Auto-Düngung: sonst bleibt der Start ruhig (Details und Schalter in der Pflege).
                    let notice = AutoDosingRules.blockedNotice(state.autoDosing)
                    if let notice { blockedCard(notice).staggeredAppear(index: 1) }

                    BalancedGrid(minWidth: cardMinWidth) {
                        ForEach(Array(summary.cards.enumerated()), id: \.element.id) { index, card in
                            let cardView = HomeCardView(card: card, showHint: card.hint != summary.hint, gauge: gauge(for: card, state: state))
                            Group {
                                if HomeRules.opensHistory(cardID: card.id) {
                                    // Tab-Wechsel: die Startseite bleibt unverändert, nichts springt.
                                    Button { app.selection = .simpleHistory } label: { cardView }
                                        .buttonStyle(.plain)
                                        .accessibilityHint("Öffnet den Verlauf")
                                } else { cardView }
                            }
                            .staggeredAppear(index: index + (notice == nil ? 1 : 2))
                        }
                    }
                }
                .padding()
                .padding(.top, top)
                .padding(.bottom, bottom)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .frame(minHeight: page, alignment: .top)   // Werte-Seite mindestens eine Bildschirmhöhe (iPad: sonst nicht erreichbar)
            }
    }

    /// Skala nur für die pH-Karte und nur mit Messwert.
    private func gauge(for card: HomeCard, state: DeviceState) -> PhGauge? {
        guard card.id == Metric.ph.rawValue else { return nil }
        return PhRules.gauge(value: state.measurements.ph, phGuard: app.settings?.phGuard, threshold: app.settings?.thresholds[.ph])
    }

    private func blockedCard(_ notice: AutoDosingText) -> some View {
        HerbsCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Automatisch düngen", systemImage: "leaf.fill")
                    .herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                StatusBadge(badgeLevel(notice.level), notice.title)
                if let detail = notice.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
            }
            .softChange(notice.title)
        }
        .accessibilityElement(children: .combine)
    }

    /// Seite 1: Bühne (Verlauf, Dekor, Pflanze) füllt den Bildschirm, das Papier-Kärtchen überlappt ihren unteren Rand,
    /// darunter der Hinweis zum Weiterwischen. Die Bühne ist Dekor (für VoiceOver verborgen); die Hauptaussage steht als
    /// ein Element im Kärtchen.
    private func hero(_ summary: HomeSummary, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            PlantHero(mood: summary.level, bottomReserve: Self.cardOverlap + 8)
                // Mindesthöhe: Das Kärtchen rutscht auch bei größter Schrift nie unter die Leiste.
                .frame(minHeight: topInset + Self.cardOverlap, maxHeight: .infinity)

            VStack(spacing: 8) {
                Text(summary.headline)
                    .font(.herbsHero)
                    .foregroundStyle(HydroColors.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .softChange(summary.headline)
                // E4: Bei „gut“ sagt die Überschrift schon alles; die Pille bliebe eine Wiederholung.
                if summary.level != .good { StatusBadge(badgeLevel(summary.level), badgeText(summary.level)) }
                if let hint = summary.hint {
                    Text(hint)
                        .font(.hydroBody)
                        .foregroundStyle(HydroColors.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                if app.dataStatus != .current { StaleLabel(since: app.lastDataAt).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
            }
            .padding(14)
            .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HydroColors.ink.opacity(0.25), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .padding(.horizontal, 12)
            .padding(.top, -Self.cardOverlap)
            .frame(maxWidth: 720)
            // Die Aussage geht vor: Bei wenig Platz (große Schrift, langer Hinweis) wird die Pflanze kleiner, nicht der Text gekürzt.
            .layoutPriority(1)
            .staggeredAppear(index: 0)

            StageLink(title: "Werte ansehen", symbol: "chevron.compact.down", toValues: true, navigator: navigator)
                .padding(.top, 4).padding(.bottom, bottomInset)
                .layoutPriority(2)
        }
    }

    private func badgeText(_ level: HomeLevel) -> String {
        switch level {
        case .good: "Alles in Ordnung"
        case .notice: "Bald nachsehen"
        case .action: "Jetzt handeln"
        case .unknown: "Stand unbekannt"
        }
    }
}

/// Knopf zum Seitenwechsel der Startseite („Werte ansehen“ unten an der Bühne, „Zur Bühne“ oben in den Werten): mindestens 44 pt hoch,
/// springt über `StageNavigator` auf die Ruhelage, ohne Layout oder Scrollposition sonst zu verändern. Am Mac (Trackpad) nur Hinweistext.
private struct StageLink: View {
    let title: String, symbol: String, toValues: Bool
    let navigator: StageNavigator

    private var label: some View {
        VStack(spacing: 2) { Image(systemName: symbol); Text(title) }
            .font(.herbsOverline).foregroundStyle(HydroColors.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }

    var body: some View {
        #if os(iOS)
        Button { navigator.go?(toValues) } label: { label }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint(toValues ? "Springt zu den Messwerten" : "Springt zurück nach oben")
        #else
        label.accessibilityHidden(true)
        #endif
    }
}

func badgeLevel(_ level: HomeLevel) -> StatusBadge.Level {
    switch level {
    case .good: .good
    case .notice: .notice
    case .action: .warning
    case .unknown: .neutral
    }
}

/// Eine Karte: Titel, Statuswort (Symbol + Wort + Farbe), Messwert klein, Handlungshinweis.
private struct HomeCardView: View {
    private var accent: Color { Metric(rawValue: card.id)?.accent ?? HydroColors.green }
    let card: HomeCard
    /// `false`, wenn derselbe Hinweis schon oben in der Hauptaussage steht.
    var showHint = true
    /// Nur bei der pH-Karte: Skala mit Marker.
    var gauge: PhGauge? = nil

    var body: some View {
        HerbsCard(symbol: card.symbol, accent: accent) {
            VStack(alignment: .leading, spacing: 10) {
                Label { Text(card.title) } icon: { ClimateGlyph(symbol: card.symbol, cardID: card.id, value: card.valueText) }
                    .herbsCardTitleStyle()
                    .foregroundStyle(HydroColors.ink)
                StatusBadge(badgeLevel(card.level), card.word)
                if let value = card.valueText {
                    Text(value).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary).rollingNumber(value)
                }
                if let statement = card.statement {
                    Text(statement).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
                if let gauge {
                    PhScale(gauge: gauge, level: card.level, caption: PhRules.caption(gauge.verdict))
                }
                if showHint, let hint = card.hint {
                    Text(hint).font(.hydroBody).foregroundStyle(HydroColors.ink)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Nur macOS (iOS nutzt `StageScroller`, gleiche Regeln). Rastet nur zwischen den zwei Seiten ein (Bühne ↔ Werte), wie ein Reel: Aus der Bühne landet jeder Wisch sofort auf einer der
/// beiden Seiten, nie dazwischen; die Richtung gibt der Finger vor (hoch = Werte, runter = Bühne). Ohne Tempo (langsames Loslassen)
/// genügen 18 % der Seitenhöhe in Wischrichtung. Aus den Werten zurück zur Bühne löst nur aus, wenn der Auslauf die Kante zwischen
/// den Seiten klar überschreitet (unter 82 %), sonst bleibt die Kante Ruhepunkt; tiefer in den Werten scrollt es frei. Die Regeln stehen in `PagingRules`.

struct StagePaging: ScrollTargetBehavior {
    let pageHeight: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let dest = PagingRules.target(start: context.originalTarget.rect.minY, proposed: target.rect.minY,
                                            velocity: context.velocity.dy, pageHeight: pageHeight) else { return }
        target.rect.origin.y = dest
    }
}

/// Ab iOS 26 blendet die Leiste den Inhalt oben weich aus; die Bühne soll bis ganz nach oben reichen.
private struct NoTopEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) { content.scrollEdgeEffectHidden(true, for: .top) } else { content }
    }
}

/// Papierstreifen hinter Uhr und Titelzeile, sobald die Bühne weggescrollt ist: Sonst laufen die Karten der Werte-Seite durch die
/// Statusleiste. Auf Seite 1 bleibt er unsichtbar (randlose Bühne). Ab iOS 18 (`onScrollGeometryChange`); davor ohne Streifen.
private struct StatusBarVeil: ViewModifier {
    let pageHeight: CGFloat
    let solid: CGFloat   // Höhe von Statusleiste + Titelzeile (`safeAreaInsets.top`); darunter folgt ein weicher Auslauf
    var model: StageOffset?   // iOS: Position vom `StageScroller`; sonst (macOS) misst `onScrollGeometryChange`
    @State private var offset: CGFloat = 0

    private func veil(_ y: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: HerbsColors.paper, location: 0), .init(color: HerbsColors.paper, location: solid / (solid + 20)),
                               .init(color: HerbsColors.paper.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: solid + 20)
            .ignoresSafeArea(edges: .top)   // sonst beginnt der Streifen erst unter der Titelzeile
            .opacity(min(1, max(0, (y - (pageHeight - 160)) / 120)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    func body(content: Content) -> some View {
        if let model {
            content.overlay(alignment: .top) { veil(model.y) }
        } else if #available(iOS 18, macOS 15, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in offset = new }
                .overlay(alignment: .top) { veil(offset) }
        } else { content }
    }
}
