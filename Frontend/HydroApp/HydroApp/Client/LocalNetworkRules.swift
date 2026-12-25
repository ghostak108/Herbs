import Foundation
import Network

/// Erkennung „Lokales Netzwerk gesperrt“ (R2). iOS hat keine Status-Abfrage für diese Berechtigung:
/// Die Sperre zeigt sich nur als Fehler von `NWBrowser`/`NWConnection` (Apple TN3179).
/// Reine Funktionen, damit `run-network-tests.sh` sie ohne Gerät prüfen kann.
nonisolated enum LocalNetworkRules {
    /// Die Erlaubnis gilt für jede Verbindung im WLAN, auch zu einer festen Adresse (Apple TN3179).
    static let deniedText = "Ohne die Erlaubnis „Lokales Netzwerk“ erreicht die App dein Herbs nicht, auch nicht über eine feste Adresse. Erlaube sie in den Systemeinstellungen, dann verbindet sich die App von allein. Dein Herbs läuft trotzdem weiter."

    /// `kDNSServiceErr_PolicyDenied`: Bonjour-Fehler bei verweigertem Zugriff.
    static let policyDenied: Int32 = -65570

    /// `true`, wenn der Fehler oder der Pfadgrund auf die verweigerte Berechtigung zeigt.
    static func isDenied(error: NWError?, pathReason: NWPath.UnsatisfiedReason? = nil) -> Bool {
        if pathReason == .localNetworkDenied { return true }
        if case .dns(let code)? = error, code == policyDenied { return true }
        return false
    }

    /// Die Sperre gilt erst, wenn sie gemeldet wurde **und** kein Gerät erreichbar war
    /// (Foren: iOS 18 lässt Zugriffe teils trotz „Verweigern“ durch; dann gibt es nichts zu melden).
    static func shouldShowDenied(signalSeen: Bool, devicesFound: Int) -> Bool {
        signalSeen && devicesFound == 0
    }
}
