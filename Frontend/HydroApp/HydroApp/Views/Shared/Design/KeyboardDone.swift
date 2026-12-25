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
    /// Die Seite zeigt „Fertig“ selbst (Einstellungen): Die Systemleiste schwebt und läge auf „Sichern“.
    @Environment(\.hasKeyboardRow) private var hasRow

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if !hasRow {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        KeyboardDoneButton()
                    }
                }
            }
        #else
        content
        #endif
    }
}

#if os(iOS)
struct KeyboardDoneButton: View {
    var body: some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        } label: {
            // Eigenes HStack statt `Label`: die Tastatur-Leiste zeigt ein `Label` sonst nur als Symbol.
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                Text("Fertig")
            }
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Fertig, Tastatur schließen")
    }
}
#endif

extension EnvironmentValues {
    @Entry var hasKeyboardRow = false
}

extension View {
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneModifier()) }

    /// Hält fest, ob die Bildschirmtastatur offen ist (Mac: nie).
    @ViewBuilder func tracksKeyboard(_ isUp: Binding<Bool>) -> some View {
        #if os(iOS)
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isUp.wrappedValue = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isUp.wrappedValue = false }
        #else
        self
        #endif
    }
}
