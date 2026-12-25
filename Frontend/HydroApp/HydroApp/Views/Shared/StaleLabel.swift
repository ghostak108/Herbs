import SwiftUI

/// „Stand vor 3 Min“ ohne Verbindung; rechnet alle 30 s neu, damit die Angabe nicht veraltet.
struct StaleLabel: View {
    let since: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let text = HomeRules.staleText(since: since, now: context.date) {
                Text(text).font(.caption).foregroundStyle(HydroColors.inkSecondary)
            }
        }
    }
}
