import SwiftUI

/// HStack bei normalen Schriftgrößen, VStack bei den großen Dynamic-Type-Stufen (Barrierefreiheit).
/// Verhindert, dass Label-Reihen bei sehr großer Schrift Zeichen für Zeichen umbrechen.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var spacing: CGFloat = 8
    var verticalAlignment: HorizontalAlignment = .leading
    @ViewBuilder var content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: verticalAlignment, spacing: spacing))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}
