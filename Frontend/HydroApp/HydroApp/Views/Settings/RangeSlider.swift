import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Regler mit zwei Griffen für eine untere und eine obere Grenze (C63). SwiftUI hat dafür nichts Fertiges.
/// Ein Griff ganz am Rand heißt „keine Grenze“ und ist dann gestrichelt. Lage, Raststufen und Griffwahl: `ThresholdRules`.
struct RangeSlider: View {
    let metric: Metric
    @Binding var threshold: Threshold
    /// Grenzen am Gerät; sie bestimmen die Skala, damit sie beim Ziehen stillsteht.
    let stored: Threshold?

    private struct Grab { let bound: ThresholdRules.Bound; let start: Double }

    @State private var grab: Grab?
    @State private var ticks = 0
    @State private var width = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let knob = 32.0

    var body: some View {
        let scale = ThresholdRules.scale(for: metric, stored: stored), travel = max(width - knob, 0)
        let lower = ThresholdRules.position(of: threshold.min, bound: .lower, scale: scale, width: travel)
        let upper = ThresholdRules.position(of: threshold.max, bound: .upper, scale: scale, width: travel)
        ZStack(alignment: .leading) {
            Capsule().fill(HydroColors.inkSecondary.opacity(0.22)).frame(height: 8).padding(.horizontal, 8)
            Capsule().fill(HydroColors.green).frame(width: max(upper - lower, 4), height: 8).offset(x: lower + knob / 2)
            handle(.lower, scale: scale).offset(x: lower)
            handle(.upper, scale: scale).offset(x: upper)
        }
        // Nur der Sprung zwischen „keine Grenze“ und dem Rand der Skala gleitet; sonst folgt der Griff dem Finger.
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: [threshold.min == nil, threshold.max == nil])
        .opacity(width > 0 ? 1 : 0)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .modifier(SidewaysDrag(
            begins: { x, right in ThresholdRules.grabbed(at: x - knob / 2, lower: lower, upper: upper, movingRight: right) != nil },
            began: { x, right in
                grab = ThresholdRules.grabbed(at: x - knob / 2, lower: lower, upper: upper, movingRight: right)
                    .map { Grab(bound: $0, start: $0 == .lower ? lower : upper) }
            },
            moved: { distance in
                guard let grab else { return }
                set(grab.bound, ThresholdRules.limit(at: grab.start + distance, bound: grab.bound, other: other(grab.bound),
                                                     metric: metric, scale: scale, width: travel))
            },
            ended: { grab = nil }))
        .hapticOnChange(ticks)
    }

    private func other(_ bound: ThresholdRules.Bound) -> Double? { bound == .lower ? threshold.max : threshold.min }

    private func set(_ bound: ThresholdRules.Bound, _ value: Double?) {
        guard value != (bound == .lower ? threshold.min : threshold.max) else { return }
        if bound == .lower { threshold.min = value } else { threshold.max = value }
        ticks += 1
    }

    private func handle(_ bound: ThresholdRules.Bound, scale: ClosedRange<Double>) -> some View {
        let value = bound == .lower ? threshold.min : threshold.max
        let held = grab?.bound == bound
        return Circle().fill(HydroColors.card)
            .overlay(Circle().strokeBorder(value == nil ? HydroColors.inkSecondary : HydroColors.brand,
                                           style: StrokeStyle(lineWidth: 2.5, dash: value == nil ? [4, 4] : [])))
            .frame(width: knob, height: knob)
            .shadow(color: .black.opacity(held ? 0.25 : 0.15), radius: held ? 6 : 3, y: 1)
            .scaleEffect(held && !reduceMotion ? 1.15 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: held)
            .zIndex(held ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel("\(HomeRules.title(for: metric)), \(ThresholdRules.word(for: metric, bound: bound))")
            .accessibilityValue(ThresholdRules.spoken(value, metric: metric))
            .accessibilityAdjustableAction { direction in
                guard direction == .increment || direction == .decrement else { return }
                set(bound, ThresholdRules.stepped(value, up: direction == .increment, bound: bound, other: other(bound), metric: metric, scale: scale))
            }
    }
}

/// Seitliches Ziehen, das dem Scrollen den Vortritt lässt: Beginnt der Finger senkrecht oder neben einem Griff, scrollt die Seite.
/// Eine `DragGesture` hielte den Finger auch dann fest, und auf dem Regler ließe sich nicht scrollen (geprüft in C63).
private struct SidewaysDrag: ViewModifier {
    /// Ort des ersten Kontakts und Zugrichtung.
    let begins: (_ x: Double, _ right: Bool) -> Bool
    let began: (_ x: Double, _ right: Bool) -> Void
    let moved: (_ distance: Double) -> Void
    let ended: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(SidewaysPan(drag: self))
        #else
        content.modifier(MouseDrag(drag: self))
        #endif
    }

    #if os(iOS)
    private struct SidewaysPan: UIGestureRecognizerRepresentable {
        let drag: SidewaysDrag

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let pan = UIPanGestureRecognizer()
            pan.maximumNumberOfTouches = 1
            pan.delegate = context.coordinator
            update(context)
            return pan
        }

        func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { update(context) }

        private func update(_ context: Context) {
            let converter = context.converter, drag = drag
            context.coordinator.begins = { pan in
                let speed = pan.velocity(in: pan.view)
                guard abs(speed.x) > abs(speed.y) else { return false }
                return drag.begins(converter.localLocation.x - (converter.localTranslation?.x ?? 0), speed.x > 0)
            }
        }

        func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
            let distance = context.converter.localTranslation?.x ?? 0
            switch pan.state {
            case .began: drag.began(context.converter.localLocation.x - distance, pan.velocity(in: pan.view).x > 0)
            case .changed: drag.moved(distance)
            case .ended, .cancelled, .failed: drag.ended()
            default: break
            }
        }

        final class Coordinator: NSObject, UIGestureRecognizerDelegate {
            var begins: (UIPanGestureRecognizer) -> Bool = { _ in false }

            func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
                (recognizer as? UIPanGestureRecognizer).map(begins) ?? false
            }
        }
    }
    #else
    /// Am Mac scrollt das Mausrad, dort gibt es den Streit nicht.
    private struct MouseDrag: ViewModifier {
        let drag: SidewaysDrag
        @State private var active = false

        func body(content: Content) -> some View {
            content.gesture(DragGesture(minimumDistance: 2)
                .onChanged { value in
                    if !active { active = true; drag.began(value.startLocation.x, value.translation.width > 0) }
                    drag.moved(value.translation.width)
                }
                .onEnded { _ in active = false; drag.ended() })
        }
    }
    #endif
}
