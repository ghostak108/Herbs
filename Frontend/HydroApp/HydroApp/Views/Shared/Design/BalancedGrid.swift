import SwiftUI

/// Raster mit Mindestbreite je Zelle (wie `GridItem(.adaptive)`), dessen **letzte Reihe die volle Breite füllt**:
/// 7 Kacheln auf 2 Spalten ergeben 2+2+2+1, die letzte Kachel ist doppelt so breit statt halb leer.
struct BalancedGrid: Layout {
    var minWidth: CGFloat
    var spacing: CGFloat = 12

    private func columns(for width: CGFloat) -> Int {
        max(1, Int(((width + spacing) / (minWidth + spacing)).rounded(.down)))
    }

    private func rows(_ count: Int, columns: Int) -> [Range<Int>] {
        stride(from: 0, to: count, by: columns).map { $0..<min($0 + columns, count) }
    }

    /// Breite einer Zelle in einer Reihe mit `n` Zellen.
    private func cellWidth(_ n: Int, total: CGFloat) -> CGFloat {
        (total - spacing * CGFloat(n - 1)) / CGFloat(n)
    }

    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let cols = columns(for: width)
        return rows(subviews.count, columns: cols).map { row in
            let w = cellWidth(row.count, total: width)
            return row.map { subviews[$0].sizeThatFits(.init(width: w, height: nil)).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minWidth
        let heights = rowHeights(subviews, width: width)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = rowHeights(subviews, width: bounds.width)
        var y = bounds.minY
        for (index, row) in rows(subviews.count, columns: columns(for: bounds.width)).enumerated() {
            let w = cellWidth(row.count, total: bounds.width)
            for (k, i) in row.enumerated() {
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(k) * (w + spacing), y: y),
                                  proposal: .init(width: w, height: heights[index]))
            }
            y += heights[index] + spacing
        }
    }
}
