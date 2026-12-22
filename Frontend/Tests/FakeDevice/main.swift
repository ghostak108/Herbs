import Darwin
import Foundation

// Fake-Gerät im WLAN: Damit lässt sich die App am echten iPhone ohne ESP32 testen (Start: `run-fake-device.sh`).
// Nur Beispieldaten aus `Frontend/Fixtures`. Jede PIN koppelt, Schalten wird mit einem Fehler beantwortet.

setbuf(stdout, nil)
let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
let port = CommandLine.arguments.count > 2 ? UInt16(CommandLine.arguments[2]) ?? 8080 : 8080
let device = FakeDevice(fixtures: fixtures, lan: true, port: port, currentTime: true, stateInterval: .seconds(2))
device.serveDefaultRoutes()

/// IPv4-Adressen der aktiven Netzwerkanschlüsse (WLAN oder Kabel), ohne den Mac selbst (127.0.0.1).
func localAddresses() -> [String] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return [] }
    defer { freeifaddrs(list) }
    return sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { entry in
        guard let item = entry?.pointee, let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
              String(cString: item.ifa_name).hasPrefix("en") else { return nil }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return String(cString: host)
    }
}

func set(_ mode: FakeDevice.WSMode, _ text: String) {
    device.mode = mode
    device.answersRest = mode != .silent
    device.route("GET /api/v1/state", 200, mode == .faulty ? device.faultyRestState : (try? Data(contentsOf: fixtures.appendingPathComponent("rest/state.json"))) ?? Data())
    print("→ \(text)")
}

print("Fake-Gerät läuft. Adresse für die App (Verbindung, Adresse selbst eintragen):")
for address in localAddresses() { print("   \(address):\(device.port)") }
print("""
Kopplung: beliebige 6-stellige PIN.
Eingabe und Return:
   n  normal (alle 2 s ein gültiger Zustand)
   f  fehlerhaft (nur unlesbare Zustände)   → App soll „gestört“ zeigen
   s  stumm (keine Antwort mehr)            → App soll „getrennt“ zeigen
   a  zwei Alarme in derselben Sekunde      → App soll zwei Meldungen zeigen
   q  beenden
""")
while let line = readLine() {
    switch line.trimmingCharacters(in: .whitespaces).lowercased() {
    case "n": set(.normal, "normal")
    case "f": set(.faulty, "fehlerhaft")
    case "s": set(.silent, "stumm")
    case "a": device.sendAlarms(["water_temp_C_high", "ph_high"]); print("→ zwei Alarme gesendet")
    case "q": device.stop(); exit(0)
    case "": break
    default: print("Unbekannt. Möglich: n, f, s, a, q")
    }
}
device.stop()
