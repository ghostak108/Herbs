import SwiftUI

/// Einfaches Startbild („Meine Kräuter“) für den Standardmodus: eine Hauptaussage in einem Satz, darunter
/// wenige Karten in Klartext. Die Logik steckt in `HomeRules` (dort getestet); hier wird nur dargestellt.
struct HomeView: View {
    @Environment(AppState.self) private var app

    var body: some View { HomeContent(app: app) }
}

private struct HomeContent: View {
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: ControlModel
    @State private var help: HelpTopic?
    /// Gemessene Höhe der Bühnenseite. Bei größter Schrift ist sie höher als der Bildschirm.
    @State private var stageHeight: CGFloat = 0
    @State private var valuesHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var textMinHeight: CGFloat = 162
    @State private var stageOffset = StageOffset()
    @State private var navigator = StageNavigator()

    init(app: AppState) { _model = State(initialValue: ControlModel(app: app)) }

    /// Bedienungshilfen-Schriften: Die Bühne scrollt frei, statt seitenweise einzurasten (sonst wäre langer Text nie ganz lesbar).
    private var freeStage: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if let state = app.state, let summary = app.homeSummary {
                content(summary, state: state)
            } else {
                NoConnectionView(place: .stage)
            }
        }
        .background(HerbsColors.paper)
        .hapticOnChange(model.quietSuccesses)
        .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { CareFeedbackCard(feedback: $0) { model.dismissFeedback() } }
        .helpSheet($help)
        // Kein sichtbarer Titel über der Bühne: Er lag auf dem Dekor und rutschte neben breiter Verbindungsanzeige zur Seite. Der Name
        // der Seite bleibt gesetzt (Bedienungshilfen, Zurück-Knopf).
        .toolbar(removing: .title)
        #if os(iOS)
        // Die Bühne läuft bis unter die Leiste: kein großer Titel, Leiste ohne eigene Fläche.
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        #if DEBUG
        .toolbar { ToolbarItem(placement: .automatic) { DebugFaultMenu() } }
        #endif
    }

    /// Höhe der Pflanze unter der Leiste bei Bedienungshilfen-Schriften.
    private static let smallPlant: CGFloat = 140

    private func content(_ summary: HomeSummary, state: DeviceState) -> some View {
        // Zwei „Seiten“ wie bei einem Reel: Seite 1 = Bühne mit Aussage (genau eine Bildschirmhöhe), Seite 2 = Werte.
        // Ein Wisch rastet auf die andere Seite ein (`StageScroller`); innerhalb der Werte scrollt es frei.
        GeometryReader { geo in
        let top = geo.safeAreaInsets.top, bottom = geo.safeAreaInsets.bottom
        let page = geo.size.height + top + bottom
        StageScroller(pageHeight: max(stageHeight, page), contentHeight: stageHeight + valuesHeight, paging: !freeStage, offset: stageOffset, navigator: navigator) {
            pageContent(summary, state: state, top: top, bottom: bottom, page: page).environment(app)
        }
        .ignoresSafeArea()
        // Freie Bühne: Der Streifen kommt schon, sobald der Text die Leiste erreicht, nicht erst an den Werten.
        .modifier(StatusBarVeil(pageHeight: freeStage ? Self.smallPlant + 80 : page, solid: top, sheetAt: max(stageHeight, page) - 190, offset: stageOffset))
        }
    }

    private func pageContent(_ summary: HomeSummary, state: DeviceState, top: CGFloat, bottom: CGFloat, page: CGFloat) -> some View {
        VStack(spacing: 0) {
                hero(summary, state: state, topInset: top, bottomInset: bottom)
                    .frame(height: freeStage ? nil : page)
                    .frame(minHeight: page, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stageHeight = $0 }

                VStack(spacing: 16) {
                    ValuesHead(line: HomeRules.valuesLine(summary.cards, data: app.dataStatus)) { navigator.go?(false) }
                        .padding(.bottom, 8)
                    // Weitere Alarme ohne eigene Karte (z. B. Speicherkarte); alles andere steht in seiner Karte.
                    ForEach(Array(summary.items.dropFirst().filter { $0.cardID == nil }.enumerated()), id: \.offset) { _, item in
                        HerbsCard(ornament: false, fill: HerbsColors.paper) {
                            VStack(alignment: .leading, spacing: 8) {
                                StatusBadge(badgeLevel(item.level), item.headline)
                                if let hint = item.hint { Text(hint).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                            }
                        }
                    }

                    // Nur bei gesperrter Auto-Düngung: sonst bleibt der Start ruhig (Details und Schalter in der Pflege).
                    let notice = AutoDosingRules.blockedNotice(state.autoDosing)
                    if let notice { blockedCard(notice, reason: state.autoDosing?.reason ?? .unknown).staggeredAppear(index: 1) }

                    ValuesList(cards: summary.cards) { gauge($0, state) }
                    .modifier(CardsRest(offset: stageOffset))
                }
                .padding(.horizontal, 20).padding(.bottom, 16)
                .padding(.top, top)
                .padding(.bottom, bottom)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .frame(minHeight: page, alignment: .top)   // Werte-Seite mindestens eine Bildschirmhöhe (iPad: sonst nicht erreichbar)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { valuesHeight = $0 }
            }
            // Immer die volle Texthöhe: Fehlte beim Runden ein Bruchteil, kürzte SwiftUI eine Zeile und die ganze Seite rutschte nach unten.
            .fixedSize(horizontal: false, vertical: true)
            // Wächst der Text, ist die Höhe im `UIHostingController` einen Moment zu klein: Ohne Ausrichtung zentriert SwiftUI den Inhalt dann,
            // und die Bühne rutscht nach oben aus dem Bild (gesehen bei größter Schrift, C61).
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    private func gauge(_ card: HomeCard, _ state: DeviceState) -> RangeGauge? {
        HomeRules.gauge(for: card, state: state, thresholds: app.settings?.thresholds, phGuard: app.settings?.phGuard)
    }

    private func blockedCard(_ notice: AutoDosingText, reason: AutoDosingBlockReason) -> some View {
        HerbsCard(ornament: false, fill: HerbsColors.paper) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Automatisch düngen", systemImage: "leaf.fill")
                    .herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                StatusBadge(badgeLevel(notice.level), AutoDosingRules.shortTitle(reason))
                if let detail = notice.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
            }
            .softChange(reason)
        }
        .accessibilityElement(children: .combine)
    }

    /// Seite 1 („Lichtung“, C54): Die Bühne endet in einem Hügel aus Papierfarbe, darauf steht die Aussage ohne Kasten, darunter
    /// schaut die Karte mit den Werten hervor (`StagePeek`). Die Bühne ist Dekor (für VoiceOver verborgen); die Hauptaussage ist ein Element.
    private func hero(_ summary: HomeSummary, state: DeviceState, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            StageHero(mood: summary.mood, topInset: topInset, pageHeight: stageHeight, offset: stageOffset)
                // Größte Schrift: fester, kleiner Platz für die Pflanze; der Text beginnt darunter und lässt sich scrollen.
                .frame(minHeight: topInset + (freeStage ? Self.smallPlant : 40), maxHeight: freeStage ? topInset + Self.smallPlant : .infinity)

            StageText(copy: StageCopy(headline: summary.headline, level: summary.level, badge: summary.level == .good ? nil : HomeRules.badge(summary),
                                      hint: summary.hint ?? (summary.level == .good ? "Du musst gerade nichts tun." : nil)),
                      stale: app.dataStatus != .current, since: app.lastDataAt)
            // Gleiche Höhe in fast allen Zuständen: Pflanze und Knöpfe bleiben stehen, wenn sich die Aussage ändert.
            .frame(minHeight: freeStage ? nil : textMinHeight)
            .padding(.horizontal, freeStage ? 14 : 24)
            .frame(maxWidth: 720)
            // Die Aussage geht vor: Bei wenig Platz (große Schrift, langer Hinweis) wird die Pflanze kleiner, nicht der Text gekürzt.
            .layoutPriority(1)
            .staggeredAppear(index: 0)

            StagePeek(values: HomeRules.peek(summary.cards, limit: freeStage ? 2 : 4) { gauge($0, state) }, action: summary.action,
                      isSending: model.isSending, stacked: freeStage, bottomInset: bottomInset, valuesHeight: valuesHeight,
                      offset: stageOffset, navigator: navigator) { run($0) }
                .padding(.top, 8)
                .layoutPriority(2)
        }
    }

    private func run(_ action: HomeAction) {
        switch action {
        case .resumePump: Task { await model.setCirculation(.auto, plainLanguage: true) }
        case .choosePlan: app.selection = .care
        case .blockHelp(let reason): help = .forBlock(reason)
        case .alarmHelp(let code): help = .forAlarm(code)
        }
    }
}

/// Bühne, die ruht, sobald die Werte-Seite steht. Eigene View, damit nur sie die Scrollposition liest.
private struct StageHero: View {
    let mood: HomeLevel
    let topInset: CGFloat
    let pageHeight: CGFloat
    let offset: StageOffset

    var body: some View { PlantHero(mood: mood, topInset: topInset, covered: offset.y > pageHeight - 1) }
}

/// Die Werte-Karten sind auch dann aufgebaut, wenn nur die Bühne zu sehen ist: Symbole und rollende Zahlen liefen dort
/// unsichtbar weiter (gemessen in C45, Werte in `APP-STATUS.md`). Eigener Modifier, damit nur er die Scrollposition liest.
private struct CardsRest: ViewModifier {
    let offset: StageOffset
    @State private var paused = false

    private var hidden: Bool { offset.y < 1 }

    func body(content: Content) -> some View {
        content
            .environment(\.decorResting, hidden || paused)
            .decorPause($paused)
    }
}

/// Texte der Bühne, die gemeinsam wechseln.
private struct StageCopy: Equatable {
    let headline: String, level: HomeLevel, badge: String?, hint: String?
}

/// Hauptaussage der Bühne. Bei einem Wechsel geht der alte Text kurz weg, dann kommt der neue: Überblendet lägen zwei Überschriften
/// übereinander. Bei „Bewegung reduzieren“ wechselt er sofort.
private struct StageText: View {
    let copy: StageCopy
    let stale: Bool
    let since: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: StageCopy?
    @State private var hidden = false

    var body: some View {
        let text = shown ?? copy
        VStack(spacing: 8) {
            BalancedText {
                Text(text.headline)
                    .font(.herbsStage)
                    .foregroundStyle(HydroColors.ink)
                    .multilineTextAlignment(.center)
                    // Umbrechen statt abschneiden; die Pflanze darüber gibt den Platz her.
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            // E4: Bei „gut“ sagt die Überschrift schon alles; die Zeile bliebe eine Wiederholung.
            if let badge = text.badge { StatusLine(level: badgeLevel(text.level), text: badge) }
            if let hint = text.hint {
                BalancedText {
                    Text(hint)
                        .font(.hydroBody)
                        .foregroundStyle(text.level == .good ? HydroColors.inkSecondary : HydroColors.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
            if stale { StaleLabel(since: since).multilineTextAlignment(.center).frame(maxWidth: .infinity) }
        }
        .opacity(hidden ? 0 : 1)
        .offset(y: hidden ? 6 : 0)
        .accessibilityElement(children: .combine)
        .task(id: copy) {      // ein neuer Wechsel bricht den alten ab; es gilt immer der letzte Stand
            if let shown, shown != copy, !reduceMotion {
                withAnimation(.easeIn(duration: 0.14)) { hidden = true }
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
            }
            shown = copy
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) { hidden = false }
        }
    }
}

/// Kopf der Werte-Seite: Griff (zurück zur Bühne), großer Titel und ein Satz, dessen erstes Wort die Ampel trägt.
private struct ValuesHead: View {
    let line: CareLine
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: back) {
                SheetGrip().frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zur Bühne")
            .accessibilityHint("Springt zurück nach oben")
            Text("Werte").font(.herbsStage).foregroundStyle(HydroColors.ink)
                .accessibilityAddTraits(.isHeader)
            SwapChange(value: line, key: { $0.word }) { line, fade in
                let word = Text(line.word).fontWeight(.semibold).foregroundStyle(badgeLevel(line.level).color)
                Text("\(word)\(Text(line.rest).foregroundStyle(HydroColors.inkSecondary))")
                    .font(.hydroBody)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(fade)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func badgeLevel(_ level: HomeLevel) -> StatusBadge.Level {
    switch level {
    case .good: .good
    case .notice: .notice
    case .action: .warning
    case .unknown: .neutral
    case .settling: .settling
    }
}

/// Streifen hinter Uhr und Titelzeile, sobald die Bühne weggescrollt ist: Sonst laufen die Werte durch die Statusleiste. Auf Seite 1
/// bleibt er unsichtbar (randlose Bühne).
private struct StatusBarVeil: ViewModifier {
    let pageHeight: CGFloat
    let solid: CGFloat   // Höhe von Statusleiste + Titelzeile (`safeAreaInsets.top`); darunter folgt ein weicher Auslauf
    /// Ab hier liegt oben das Blatt mit den Werten statt Papier: Der Streifen nimmt dessen Farbe an.
    let sheetAt: CGFloat
    let offset: StageOffset

    func body(content: Content) -> some View {
        let color = HerbsColors.paper.mix(with: HydroColors.card, by: min(1, max(0, (offset.y - sheetAt) / 60)))
        content.overlay(alignment: .top) {
            LinearGradient(stops: [.init(color: color, location: 0), .init(color: color, location: solid / (solid + 20)),
                                   .init(color: color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: solid + 20)
                .ignoresSafeArea(edges: .top)   // sonst beginnt der Streifen erst unter der Titelzeile
                .opacity(min(1, max(0, (offset.y - (pageHeight - 160)) / 120)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
