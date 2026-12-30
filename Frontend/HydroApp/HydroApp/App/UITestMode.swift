import Foundation

/// Speicher für die Einstellungen der App. Oberflächentests bekommen einen eigenen, bei jedem Start leeren:
/// So beginnt jeder Test gleich, und die echten Einstellungen bleiben unberührt.
enum AppDefaults {
    #if DEBUG
    static let store: UserDefaults = UITestMode.isOn ? UITestMode.freshStore() : .standard
    #else
    static let store: UserDefaults = .standard
    #endif
}

#if DEBUG
/// Start für `HydroAppUITests` (C73), nur in Debug-Builds: `-UITestMode` und dahinter, was vorbelegt ist.
/// `-UITestTab <AppSection>`, `-UITestDeveloper YES`, `-UITestWelcome YES` (erster Start). Das Gerät ist immer simuliert.
enum UITestMode {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-UITestMode")

    static var tab: AppSection? {
        guard isOn else { return nil }
        return UserDefaults.standard.string(forKey: "UITestTab").flatMap(AppSection.init)
    }

    #if os(iOS)
    /// `-WidgetDemo <Fall>`: fester Stand im Widget (C83).
    static var widgetDemo: WidgetDemo? {
        isOn ? UserDefaults.standard.string(forKey: "WidgetDemo").flatMap(WidgetDemo.init) : nil
    }
    #endif

    fileprivate static func freshStore() -> UserDefaults {
        let name = "HydroAppUITests"
        guard let store = UserDefaults(suiteName: name) else { preconditionFailure("Testspeicher fehlt") }
        store.removePersistentDomain(forName: name)
        let arguments = UserDefaults.standard
        store.set((arguments.bool(forKey: "UITestDeveloper") ? AppMode.developer : .standard).rawValue, forKey: AppMode.storageKey)
        store.set(!arguments.bool(forKey: "UITestWelcome"), forKey: WelcomeRules.seenKey)
        store.set(DeviceSource.mock.rawValue, forKey: DeviceSource.storageKey)
        store.set(true, forKey: AppMode.noticeShownKey)
        return store
    }
}
#endif
