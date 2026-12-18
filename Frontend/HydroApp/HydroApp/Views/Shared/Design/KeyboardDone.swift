import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Haken „Fertig“ über der Tastatur. Zahlen-, PIN- und URL-Tastaturen haben keine Eingabetaste; ohne diesen Knopf
/// käme man aus dem Feld nur durch Wegtippen. Der Modifier hängt am Container (`Form`/`ScrollView`), nicht am Feld:
/// mehrere Tastatur-Werkzeugleisten in einer Ansicht würden den Knopf doppeln. Wegziehen im Scrollen schließt die
/// Tastatur ebenfalls. Auf dem Mac gibt es keine Bildschirmtastatur, dort bleibt alles unverändert.
/// Jedes Eingabefeld der App liegt in einem Container mit `.keyboardDoneButton()` (Prüfung: `run-settings-tests.sh`).
struct KeyboardDoneModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    } label: {
                        // Eigenes HStack statt `Label`: die Tastatur-Leiste zeigt ein `Label` sonst nur als Symbol.
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                            Text("Fertig")
                        }
                        .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Fertig, Tastatur schließen")
                }
            }
        #else
        content
        #endif
    }
}

extension View {
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneModifier()) }
}
