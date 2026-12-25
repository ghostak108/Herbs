import SwiftUI

/// Scroll-Position der Startseite für den Statusleisten-Schleier. Nur dieser liest sie; der gehostete Inhalt wird davon nicht neu gerechnet.
@Observable final class StageOffset { var y: CGFloat = 0 }

/// Brücke für die Karte „Werte ansehen“ und den Griff „Zur Bühne“: der Scroll-Container hängt hier seine Sprung-Funktion ein.
final class StageNavigator { var go: ((_ toValues: Bool) -> Void)? }

#if os(iOS)
import UIKit

/// Startseite als UIKit-`UIScrollView` mit genau EINEM Einrast-Mechanismus: `scrollViewWillEndDragging` setzt das Ziel
/// (`PagingRules.target`), das System-Abbremsen landet exakt dort. Kein `ScrollPosition`, kein Timer. Sicherheitsnetz: Endet die
/// Bewegung trotzdem zwischen den Seiten (z. B. Antippen stoppt den Auslauf), gleitet `PagingRules.restCorrection` zur näheren Seite.
struct StageScroller<Content: View>: UIViewControllerRepresentable {
    let pageHeight: CGFloat
    /// Gemessene Höhe von Bühne und Werten zusammen.
    let contentHeight: CGFloat
    /// `false` bei Bedienungshilfen-Schriften: frei scrollen, nichts rastet ein. Die Knöpfe springen weiter.
    let paging: Bool
    let offset: StageOffset
    let navigator: StageNavigator
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIViewController(context: Context) -> StageScrollController<Content> {
        StageScrollController(rootView: content())
    }

    func updateUIViewController(_ vc: StageScrollController<Content>, context: Context) {
        vc.hosting.rootView = content()
        // Wechselt nur der Inhalt, meldet das Hosting seine neue Höhe nicht: Unten fehlte dann ein Stück zum Scrollen (gemessen in C61).
        if vc.contentHeight != contentHeight { vc.hosting.view.invalidateIntrinsicContentSize() }
        vc.contentHeight = contentHeight
        vc.pageHeight = pageHeight
        vc.paging = paging
        vc.offset = offset
        vc.reduceMotion = reduceMotion
        navigator.go = { [weak vc] toValues in vc?.go(toValues: toValues) }
    }
}

final class StageScrollController<Content: View>: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let hosting: UIHostingController<Content>
    private let scrollView = UIScrollView()
    var pageHeight: CGFloat = 0
    var contentHeight: CGFloat = 0
    var paging = true
    private var snapHeight: CGFloat { paging ? pageHeight : 0 }
    var offset: StageOffset?
    var reduceMotion = false
    /// Bis dahin läuft die Knopf-Animation; das Sicherheitsnetz wartet (sonst zieht das Loslassen des Fingers sie zur nächsten Seite zurück).
    private var jumpingUntil = Date.distantPast
    /// Ziel des laufenden Sprungs: Hält ein zweiter Tipp ihn an, geht es dorthin weiter statt zur näheren Seite. Wischen hebt es auf.
    private var jumpTarget: CGFloat?

    init(rootView: Content) {
        hosting = UIHostingController(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.topEdgeEffect.isHidden = true   // die Bühne soll bis ganz nach oben reichen
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        addChild(hosting)
        hosting.sizingOptions = .intrinsicContentSize
        hosting.safeAreaRegions = []   // Ränder kommen als Zahlen von `HomeView`, nicht vom System
        hosting.view.backgroundColor = .clear
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hosting.view)
        hosting.didMove(toParent: self)

        let content = scrollView.contentLayoutGuide, frame = scrollView.frameLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor), scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor), scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: content.topAnchor), hosting.view.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: content.leadingAnchor), hosting.view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            hosting.view.widthAnchor.constraint(equalTo: frame.widthAnchor),
        ])

        // Reines Antippen (ohne Wischen) stoppt einen Auslauf, ohne dass der Scroll-Delegate etwas erfährt: Berührungsende prüfen.
        let touch = UILongPressGestureRecognizer(target: self, action: #selector(touched(_:)))
        touch.minimumPressDuration = 0
        touch.cancelsTouchesInView = false
        touch.delegate = self
        scrollView.addGestureRecognizer(touch)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func touched(_ g: UILongPressGestureRecognizer) {
        guard g.state == .ended || g.state == .cancelled else { return }
        settleIfResting(after: 0.08)
    }

    /// Knopf: direkt auf eine Ruhelage (kein Wisch, daher kein `willEndDragging`); Animation nur ohne „Bewegung reduzieren“.
    func go(toValues: Bool) {
        let y = PagingRules.restOffset(toValues: toValues, pageHeight: pageHeight)
        if !reduceMotion {
            jumpingUntil = Date().addingTimeInterval(0.6)
            jumpTarget = y
            // Ein Doppeltipp auf „Werte ansehen“ traf sonst die Zeile, die gerade unter dem Finger ankommt (OP-98). Wischen geht weiter.
            hosting.view.isUserInteractionEnabled = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, Date() >= jumpingUntil else { return }
                hosting.view.isUserInteractionEnabled = true
            }
        }
        scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: !reduceMotion)
        if !reduceMotion { settleIfResting(after: 0.7) }   // Wurde die Animation unterbrochen, korrigiert das Netz danach
    }

    // MARK: Einrasten

    func scrollViewWillEndDragging(_ sv: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let dest = PagingRules.target(start: sv.contentOffset.y, proposed: targetContentOffset.pointee.y,
                                            velocity: velocity.y, pageHeight: snapHeight) else { return }
        targetContentOffset.pointee.y = dest
    }

    func scrollViewWillBeginDragging(_ sv: UIScrollView) {
        jumpingUntil = .distantPast
        jumpTarget = nil
        hosting.view.isUserInteractionEnabled = true
    }
    func scrollViewDidScroll(_ sv: UIScrollView) { offset?.y = sv.contentOffset.y }
    func scrollViewDidEndDecelerating(_ sv: UIScrollView) { settleIfResting(after: 0) }
    func scrollViewDidEndScrollingAnimation(_ sv: UIScrollView) { settleIfResting(after: 0) }
    func scrollViewDidEndDragging(_ sv: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { settleIfResting(after: 0) } }

    private func settleIfResting(after delay: TimeInterval) {
        let work: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, Date() >= jumpingUntil, !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating else { return }
            let now = scrollView.contentOffset.y
            let unfinished = jumpTarget.flatMap { abs($0 - now) > 1 ? $0 : nil }
            jumpTarget = nil
            guard let dest = unfinished ?? PagingRules.restCorrection(offset: now, pageHeight: snapHeight) else { return }
            scrollView.setContentOffset(CGPoint(x: 0, y: dest), animated: !reduceMotion)
        }
        if delay == 0 { DispatchQueue.main.async(execute: work) }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }
}
#else
/// Mac: gleiche Schnittstelle und gleiche Regeln mit der `ScrollView` von SwiftUI (Trackpad und Maus brauchen kein Sicherheitsnetz).
struct StageScroller<Content: View>: View {
    let pageHeight: CGFloat
    let contentHeight: CGFloat
    let paging: Bool
    let offset: StageOffset
    let navigator: StageNavigator
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView { content() }
            .scrollPosition($position)
            .scrollTargetBehavior(StagePaging(pageHeight: paging ? pageHeight : 0))
            .scrollEdgeEffectHidden(true, for: .top)   // die Bühne soll bis ganz nach oben reichen
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in offset.y = new }
            .onChange(of: pageHeight, initial: true) { _, height in
                navigator.go = { toValues in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) {
                        position.scrollTo(y: PagingRules.restOffset(toValues: toValues, pageHeight: height))
                    }
                }
            }
    }
}

/// Rastet nur zwischen den zwei Seiten ein (Bühne ↔ Werte), wie ein Reel: Aus der Bühne landet jeder Wisch sofort auf einer der
/// beiden Seiten, nie dazwischen; die Richtung gibt der Finger vor (hoch = Werte, runter = Bühne). Ohne Tempo (langsames Loslassen)
/// genügen 18 % der Seitenhöhe in Wischrichtung. Aus den Werten zurück zur Bühne löst nur aus, wenn der Auslauf die Kante zwischen
/// den Seiten klar überschreitet (unter 82 %), sonst bleibt die Kante Ruhepunkt; tiefer in den Werten scrollt es frei. Die Regeln stehen in `PagingRules`.
private struct StagePaging: ScrollTargetBehavior {
    let pageHeight: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let dest = PagingRules.target(start: context.originalTarget.rect.minY, proposed: target.rect.minY,
                                            velocity: context.velocity.dy, pageHeight: pageHeight) else { return }
        target.rect.origin.y = dest
    }
}
#endif
