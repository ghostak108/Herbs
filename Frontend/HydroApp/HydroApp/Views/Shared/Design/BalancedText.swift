import SwiftUI

/// Bricht mehrzeilige Überschriften ausgewogen um: gleiche Zeilenzahl, aber so schmal wie möglich. Aus „… geht / es gut“ wird
/// „Deinen Kräutern / geht es gut“. SwiftUI kennt dafür keinen eigenen Schalter.
struct BalancedText: Layout {
    private func fit(_ proposal: ProposedViewSize, _ text: LayoutSubview) -> CGSize {
        let ideal = text.sizeThatFits(.unspecified)
        guard let width = proposal.width, width.isFinite, ideal.width > width else { return ideal }
        let height = text.sizeThatFits(.init(width: width, height: nil)).height
        var low = width / 2, high = width
        // Sieben Halbierungen genügen für rund 2 pt Genauigkeit.
        for _ in 0..<7 {
            let mid = (low + high) / 2
            if text.sizeThatFits(.init(width: mid, height: nil)).height > height + 0.5 { low = mid } else { high = mid }
        }
        return CGSize(width: high.rounded(.up), height: height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { fit(proposal, $0) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        text.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .init(width: bounds.width, height: bounds.height))
    }
}
