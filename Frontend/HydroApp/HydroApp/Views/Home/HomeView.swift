import SwiftUI

/// Einfaches Startbild („Meine Kräuter“) für den Standardmodus: eine Hauptaussage in einem Satz, darunter
/// wenige Karten in Klartext. Die Logik steckt in `HomeRules` (dort getestet); hier wird nur dargestellt.
struct HomeView: View {
    @Environment(AppState.self) private var app

    @ScaledMetric(relativeTo: .body) private var cardMinWidth: CGFloat = 260

    var body: some View {
        Group {
            if let state = app.state {
                content(HomeRules.summary(state: state, thresholds: app.settings?.thresholds,
                                          offline: app.connection == .disconnected, phGuard: app.settings?.phGuard),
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
        ScrollView {
            VStack(spacing: 0) {
                hero(summary, bottomInset: bottom).frame(height: page)

                VStack(spacing: 16) {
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
                            HomeCardView(card: card, showHint: card.hint != summary.hint, gauge: gauge(for: card, state: state))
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
        .modifier(ReelSnap(pageHeight: page))
        .ignoresSafeArea()
        .modifier(NoTopEdgeEffect())
        .modifier(StatusBarVeil(pageHeight: page, solid: top))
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
                    .font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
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
    private func hero(_ summary: HomeSummary, bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            PlantHero(mood: summary.level, bottomReserve: Self.cardOverlap + 8)
                .frame(maxHeight: .infinity)

            VStack(spacing: 8) {
                Text(summary.headline)
                    .font(.herbsHero)
                    .foregroundStyle(HydroColors.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .softChange(summary.headline)
                StatusBadge(badgeLevel(summary.level), badgeText(summary.level))
                if let hint = summary.hint {
                    Text(hint)
                        .font(.hydroBody)
                        .foregroundStyle(HydroColors.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(14)
            .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(HydroColors.ink.opacity(0.25), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .padding(.horizontal, 12)
            .padding(.top, -Self.cardOverlap)
            .frame(maxWidth: 720)
            .staggeredAppear(index: 0)

            VStack(spacing: 2) {
                Image(systemName: "chevron.compact.down")
                Text("Werte ansehen")
            }
            .font(.herbsOverline).foregroundStyle(HydroColors.inkSecondary)
            .padding(.top, 12).padding(.bottom, bottomInset + 8)
            .accessibilityHidden(true)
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
                Label(card.title, systemImage: card.symbol)
                    .font(.herbsCardTitle)
                    .foregroundStyle(HydroColors.ink)
                StatusBadge(badgeLevel(card.level), card.word)
                if let value = card.valueText {
                    Text(value).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary).rollingNumber(value)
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

/// Rastet nur zwischen den zwei Seiten ein (Bühne ↔ Werte), wie ein Reel: Aus der Bühne landet jeder Wisch sofort auf einer der
/// beiden Seiten, nie dazwischen; die Richtung gibt der Finger vor (hoch = Werte, runter = Bühne). Ohne Tempo (langsames Loslassen)
/// genügen 18 % der Seitenhöhe in Wischrichtung. Aus den Werten zurück zur Bühne löst nur aus, wenn der Auslauf die Kante zwischen
/// den Seiten klar überschreitet (unter 82 %), sonst bleibt die Kante Ruhepunkt; tiefer in den Werten scrollt es frei. Die Regeln stehen in `PagingRules`.
struct StagePaging: ScrollTargetBehavior {
    let pageHeight: CGFloat
    /// Meldet das Ziel, wenn eingerastet wird (damit `ReelSnap` den Weg selbst straff animieren kann).
    var onSnap: ((CGFloat) -> Void)?

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let dest = PagingRules.target(start: context.originalTarget.rect.minY, proposed: target.rect.minY,
                                            velocity: context.velocity.dy, pageHeight: pageHeight) else { return }
        target.rect.origin.y = dest
        onSnap?(dest)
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
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in offset = new }
                .overlay(alignment: .top) {
                    LinearGradient(stops: [.init(color: HerbsColors.paper, location: 0), .init(color: HerbsColors.paper, location: solid / (solid + 20)),
                                           .init(color: HerbsColors.paper.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: solid + 20)
                        .ignoresSafeArea(edges: .top)   // sonst beginnt der Streifen erst unter der Titelzeile
                        .opacity(min(1, max(0, (offset - (pageHeight - 160)) / 120)))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else { content }
    }
}

/// Reel-Gefühl: Das Ziel bestimmt `StagePaging`; der Weg dorthin ist beim Einrasten eine straffe Animation (ca. 0,25 s) statt
/// des trägen System-Auslaufs (über 1 s). Ab iOS 18 (`ScrollPosition`); davor bleibt es beim System-Auslauf.
private struct ReelSnap: ViewModifier {
    let pageHeight: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) { Snapping(pageHeight: pageHeight, content: content) }
        else { content.scrollTargetBehavior(StagePaging(pageHeight: pageHeight)) }
    }

    /// Messwerte ohne Neuzeichnen: Ein `@State`-Wert, der sich je Bild ändert, würde `body` laufend neu berechnen, und SwiftUI
    /// würde das Ziel (`updateTarget`) mitten im Wischen erneut abfragen (Befund F13: Animation kämpft gegen den Finger).
    @available(iOS 18, macOS 15, *)
    private final class Tracker { var offset: CGFloat = 0; var phase = ScrollPhase.idle; var lastSnap = Date.distantPast }

    @available(iOS 18, macOS 15, *)
    private struct Snapping<C: View>: View {
        let pageHeight: CGFloat
        let content: C
        @State private var position = ScrollPosition()
        @State private var tracker = Tracker()
        @State private var settling: Task<Void, Never>?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private func glide(to dest: CGFloat) {
            withAnimation(reduceMotion ? .smooth(duration: 0.2) : .snappy(duration: 0.25)) { position.scrollTo(y: dest) }
        }

        /// Ruhe-Korrektur (Befund F13): Unterbricht ein Finger die Animation, gibt es kein neues Ziel. Bleibt die Position in Ruhe
        /// zwischen den Seiten stehen, gleitet sie zur näheren Seite; ein Versuch, der unter dem noch liegenden Finger verpufft, wird wiederholt.
        private func settle() {
            settling?.cancel()
            settling = Task { @MainActor in
                var wait = 700   // erst abwarten: Lässt der Finger los, liefert `StagePaging` das Ziel (dann ist keine Korrektur nötig)
                for _ in 0..<4 {
                    try? await Task.sleep(for: .milliseconds(wait))
                    wait = 200
                    guard !Task.isCancelled, let dest = PagingRules.restCorrection(offset: tracker.offset, pageHeight: pageHeight) else { return }
                    position.scrollTo(y: tracker.offset)   // nach unterbrochener Animation erst die veraltete Position zurücksetzen, sonst bewegt sich nichts
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled else { return }
                    glide(to: dest)
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        }

        var body: some View {
            content
                .scrollPosition($position)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in tracker.offset = new }
                .onScrollPhaseChange { _, new in
                    tracker.phase = new
                    if new == .idle { settle() } else if new != .animating { settling?.cancel() }
                }
                .scrollTargetBehavior(StagePaging(pageHeight: pageHeight) { dest in
                    // Nur nach dem Loslassen gleiten, höchstens einmal je 0,35 s (`updateTarget` läuft mehrfach je Wisch).
                    DispatchQueue.main.async {
                        guard tracker.phase != .interacting, abs(tracker.offset - dest) > 0.5, Date().timeIntervalSince(tracker.lastSnap) > 0.35 else { return }
                        tracker.lastSnap = Date()
                        settling?.cancel()
                        // Nach einer unterbrochenen Animation (Phase `idle`) ohne Animation setzen: Das System hat die Position schon selbst bewegt.
                        if tracker.phase == .idle { position.scrollTo(y: dest) } else { glide(to: dest) }
                    }
                })
        }
    }
}
