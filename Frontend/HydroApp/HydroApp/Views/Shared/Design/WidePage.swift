import SwiftUI

// Breite Flächen (iPad, Mac; C51): Seitentitel im Inhalt, Karten in zwei Spalten.

extension EnvironmentValues {
    /// Seitentitel, den `PageIntro` selbst zeigt, bündig zu den Karten. `nil` = der Titel steht in der Navigationsleiste (iPhone).
    @Entry var pageTitle: String?
}

/// Karten in zwei Spalten, sobald jede mindestens `minColumn` breit wird, sonst untereinander. Die Reihenfolge läuft zeilenweise,
/// Karten einer Zeile bekommen dieselbe Höhe angeboten. Ein Layout statt zweier Zweige: Beim Verkleinern des Fensters behalten die Karten ihren Zustand.
struct WideColumns: Layout {
    var spacing: CGFloat = 16
    var minColumn: CGFloat = 380

    private struct Row { var items: [LayoutSubview]; var width: CGFloat; var heights: [CGFloat]; var height: CGFloat { heights.max() ?? 0 } }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        let half = (width - spacing) / 2, two = half >= minColumn
        var groups: [[LayoutSubview]] = []
        for view in subviews {
            if two, !view[FullWidth.self], let last = groups.last, last.count == 1, !last[0][FullWidth.self] { groups[groups.count - 1].append(view) }
            else { groups.append([view]) }
        }
        return groups.map { items in
            let itemWidth = two && !items[0][FullWidth.self] ? half : width
            return Row(items: items, width: itemWidth, heights: items.map { $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height })
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minColumn, rows = rows(width, subviews)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            for (index, view) in row.items.enumerated() {
                // Nur die kürzere Karte strecken. Mit fester Höhe ohne Spielraum verkleinert `minimumScaleFactor` sonst den Kartentitel.
                let height = row.heights[index] < row.height - 1 ? row.height : nil
                view.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (row.width + spacing), y: y), proposal: ProposedViewSize(width: row.width, height: height))
            }
            y += row.height + spacing
        }
    }

    fileprivate struct FullWidth: LayoutValueKey { static let defaultValue = false }
}

extension View {
    /// Nimmt in `WideColumns` eine ganze Zeile ein.
    func fullWidthInColumns() -> some View { layoutValue(key: WideColumns.FullWidth.self, value: true) }
}
