import SwiftUI

/// Scroll-Position der Startseite für den Statusleisten-Schleier. Nur dieser liest sie; der gehostete Inhalt wird davon nicht neu gerechnet.
@Observable final class StageOffset { var y: CGFloat = 0 }

/// Brücke für die Knöpfe „Werte ansehen“ / „Zur Bühne“: der Scroll-Container hängt hier seine Sprung-Funktion ein (nur iOS; am Mac bleibt sie leer).
final class StageNavigator { var go: ((_ toValues: Bool) -> Void)? }

#if os(iOS)
import UIKit

/// Startseite als UIKit-`UIScrollView` mit genau EINEM Einrast-Mechanismus: `scrollViewWillEndDragging` setzt das Ziel
/// (`PagingRules.target`), das System-Abbremsen landet exakt dort. Kein `ScrollPosition`, kein Timer. Sicherheitsnetz: Endet die
/// Bewegung trotzdem zwischen den Seiten (z. B. Antippen stoppt den Auslauf), gleitet `PagingRules.restCorrection` zur näheren Seite.
struct StageScroller<Content: View>: UIViewControllerRepresentable {
    let pageHeight: CGFloat
    let offset: StageOffset
    let navigator: StageNavigator
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIViewController(context: Context) -> StageScrollController<Content> {
        StageScrollController(rootView: content())
    }

    func updateUIViewController(_ vc: StageScrollController<Content>, context: Context) {
        vc.hosting.rootView = content()
        vc.pageHeight = pageHeight
        vc.offset = offset
        vc.reduceMotion = reduceMotion
        navigator.go = { [weak vc] toValues in vc?.go(toValues: toValues) }
    }
}

final class StageScrollController<Content: View>: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let hosting: UIHostingController<Content>
    private let scrollView = UIScrollView()
    var pageHeight: CGFloat = 0
    var offset: StageOffset?
    var reduceMotion = false
    /// Bis dahin läuft die Knopf-Animation; das Sicherheitsnetz wartet (sonst zieht das Loslassen des Fingers sie zur nächsten Seite zurück).
    private var jumpingUntil = Date.distantPast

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
        if #available(iOS 26, *) { scrollView.topEdgeEffect.isHidden = true }   // die Bühne soll bis ganz nach oben reichen
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        addChild(hosting)
        hosting.sizingOptions = .intrinsicContentSize
        if #available(iOS 16.4, *) { hosting.safeAreaRegions = [] }   // Ränder kommen als Zahlen von `HomeView`, nicht vom System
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
        if !reduceMotion { jumpingUntil = Date().addingTimeInterval(0.6) }
        scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: !reduceMotion)
        if !reduceMotion { settleIfResting(after: 0.7) }   // Wurde die Animation unterbrochen, korrigiert das Netz danach
    }

    // MARK: Einrasten

    func scrollViewWillEndDragging(_ sv: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let dest = PagingRules.target(start: sv.contentOffset.y, proposed: targetContentOffset.pointee.y,
                                            velocity: velocity.y, pageHeight: pageHeight) else { return }
        targetContentOffset.pointee.y = dest
    }

    func scrollViewWillBeginDragging(_ sv: UIScrollView) { jumpingUntil = .distantPast }
    func scrollViewDidScroll(_ sv: UIScrollView) { offset?.y = sv.contentOffset.y }
    func scrollViewDidEndDecelerating(_ sv: UIScrollView) { settleIfResting(after: 0) }
    func scrollViewDidEndScrollingAnimation(_ sv: UIScrollView) { settleIfResting(after: 0) }
    func scrollViewDidEndDragging(_ sv: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { settleIfResting(after: 0) } }

    private func settleIfResting(after delay: TimeInterval) {
        let work = { [weak self] in
            guard let self, Date() >= jumpingUntil, !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating else { return }
            guard let dest = PagingRules.restCorrection(offset: scrollView.contentOffset.y, pageHeight: pageHeight) else { return }
            scrollView.setContentOffset(CGPoint(x: 0, y: dest), animated: !reduceMotion)
        }
        if delay == 0 { DispatchQueue.main.async(execute: work) }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }
}
#endif
