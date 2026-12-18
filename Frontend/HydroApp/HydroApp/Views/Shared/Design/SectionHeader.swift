import SwiftUI

/// Abschnittsüberschrift mit optionalem Symbol und Erklärzeile.
struct SectionHeader: View {
    let title: String
    let subtitle: String?
    let systemImage: String?

    init(_ title: String, subtitle: String? = nil, systemImage: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage).foregroundStyle(HydroColors.green).accessibilityHidden(true)
                }
                Text(title).font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
            }
            if let subtitle {
                Text(subtitle).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
