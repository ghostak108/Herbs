import Foundation

/// Welches Gerät die App benutzt (`@AppStorage("deviceSource")`).
enum DeviceSource: String, CaseIterable, Identifiable {
    case mock, device

    var id: Self { self }

    static let storageKey = "deviceSource"

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    /// Vorgabe ohne gespeicherte Wahl. Im Release nie der Mock: Erfundene Werte dürfen nicht echt aussehen.
    static let preset: DeviceSource = isDebugBuild ? .mock : .device

    var title: String {
        switch self {
        case .mock: "Simuliertes Gerät"
        case .device: "Echtes Gerät"
        }
    }
}

/// Wie die App das Gerät findet (`ConnectionManager`, Phase 7).
enum ConnectionMode: String, CaseIterable, Identifiable {
    case automatic, manual

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Automatisch (Bonjour)"
        case .manual: "Manuelle Adresse"
        }
    }
}

enum ConnectionSettings {
    /// Simuliertes Gerät nur im Entwicklermodus oder in Debug-Builds.
    static func mockAllowed(_ mode: AppMode, debug: Bool = DeviceSource.isDebugBuild) -> Bool {
        debug || mode == .developer
    }

    /// Welche Quelle wirklich gilt; `nil` = noch nicht eingerichtet (dann sucht die App nicht).
    /// `knowsDevice`: Es gab schon einmal ein echtes Gerät (gespeicherte Adresse).
    static func source(stored: DeviceSource?, mode: AppMode, knowsDevice: Bool, debug: Bool) -> DeviceSource? {
        switch stored {
        case .device: .device
        case .mock where mockAllowed(mode, debug: debug): .mock
        case .mock: knowsDevice ? .device : nil
        case nil: debug ? .mock : nil
        }
    }
}
