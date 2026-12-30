import Foundation
import Security

/// Bearer-Token im Schlüsselbund, je `device_id` (API.md Abschnitt 2). Die PIN wird nie gespeichert.
/// Nicht in `@AppStorage` oder Dateien: das Token gibt Steuerzugriff auf Pumpen.
nonisolated struct TokenStore: Sendable {
    var service = "HydroApp.deviceToken"
    /// Mac: derselbe geschützte Schlüsselbund wie auf dem iPhone statt des alten in einer Datei (TN3137), nur dort gilt „nur dieses Gerät“.
    /// Er verlangt eine signierte App mit Schlüsselbund-Gruppe; unsignierte Testprogramme setzen `false`. Auf iOS ohne Wirkung.
    var usesDataProtection = true

    private func query(_ deviceId: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: deviceId,
         kSecUseDataProtectionKeychain as String: usesDataProtection]
    }

    func token(for deviceId: String) -> String? {
        var q = query(deviceId)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Ersetzt ein vorhandenes Token. `false`, wenn der Schlüsselbund das Speichern ablehnt.
    @discardableResult
    func save(_ token: String, for deviceId: String) -> Bool {
        delete(deviceId: deviceId)
        var q = query(deviceId)
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    func delete(deviceId: String) {
        SecItemDelete(query(deviceId) as CFDictionary)
    }
}
