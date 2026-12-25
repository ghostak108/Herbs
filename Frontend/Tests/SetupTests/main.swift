import Foundation

// Test der Einrichtung (SetupRules). Aufruf: run-setup-tests.sh
var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

// Schritte mit und ohne PIN
check(SetupRules.steps(pairingNeeded: true) == [.device, .pairing, .name, .herbs, .summary], "fünf Schritte mit PIN")
check(SetupRules.steps(pairingNeeded: false) == [.device, .name, .herbs, .summary], "vier Schritte ohne PIN")
check(SetupRules.count(pairingNeeded: true) == 5 && SetupRules.count(pairingNeeded: false) == 4, "Anzahl")
check(SetupRules.number(of: .device, pairingNeeded: false) == 1 && SetupRules.number(of: .name, pairingNeeded: false) == 2, "Nummern ohne PIN")
check(SetupRules.number(of: .name, pairingNeeded: true) == 3 && SetupRules.number(of: .summary, pairingNeeded: true) == 5, "Nummern mit PIN")
check(SetupRules.number(of: .pairing, pairingNeeded: false) == 1, "PIN-Schritt ohne PIN fällt auf 1")

// Vor und zurück
check(SetupRules.next(after: .device, pairingNeeded: true) == .pairing, "nach Gerät kommt PIN")
check(SetupRules.next(after: .device, pairingNeeded: false) == .name, "ohne PIN springt Gerät auf Name")
check(SetupRules.next(after: .summary, pairingNeeded: true) == nil, "nach der Zusammenfassung nichts")
check(SetupRules.previous(before: .name, pairingNeeded: true) == .pairing, "vor Name kommt PIN")
check(SetupRules.previous(before: .name, pairingNeeded: false) == .device, "vor Name ohne PIN: Gerät")
check(SetupRules.previous(before: .device, pairingNeeded: true) == nil, "vor dem ersten nichts")
for needed in [true, false] {
    var step: SetupStep? = .device
    var seen = 0
    while let s = step { seen += 1; step = SetupRules.next(after: s, pairingNeeded: needed) }
    check(seen == SetupRules.count(pairingNeeded: needed), "Durchlauf vollständig (PIN \(needed))")
}

// Eingaben
check(SetupRules.cleanedName("  Herbs Küche ") == "Herbs Küche", "Name getrimmt")
check(SetupRules.cleanedName("   ") == nil && SetupRules.cleanedName("") == nil, "leerer Name abgelehnt")
check(SetupRules.cleanedPin(" 483920 ") == "483920", "PIN getrimmt")
check(SetupRules.cleanedPin("  ") == nil, "leere PIN abgelehnt")

// Texte und Konstanten: nichts erfinden
check(SetupRules.doneKey == "setupDone", "Merker-Schlüssel")
check(SetupRules.searchTimeout == 15, "Zeitüberschreitung 15 s")
check(SetupRules.simulatedSearch < SetupRules.searchTimeout, "Simulation schneller als Zeitüberschreitung")
check(SetupRules.herbsKind == "Küchenkräuter", "feste Kräuterart")
check(SetupRules.notFoundHints.count == 3, "drei Hinweise")
check(SetupRules.notFoundHints.contains { $0.text.contains("2,4-GHz") }, "Hinweis 2,4 GHz")
check(SetupRules.askText.contains("Erlauben") && !SetupRules.askText.contains("iOS"), "Erklärung vor der Systemabfrage, gilt auch am Mac")
check(SetupRules.pinText.contains("Aufkleber") && SetupRules.pinText.contains("nicht gespeichert"), "sagt, wo die PIN steht")
check(LocalNetworkRules.deniedText.contains("Lokales Netzwerk"), "Weg zu den iOS-Einstellungen")
check(LocalNetworkRules.deniedText.contains("auch nicht über eine feste Adresse"), "Feste Adresse ist kein Ausweg")
let digits = CharacterSet.decimalDigits
for text in [SetupRules.herbsText, SetupRules.askText, SetupRules.pinText, LocalNetworkRules.deniedText] + SetupRules.notFoundHints.map(\.text) {
    // Keine Zahlen außer der Funkangabe „2,4-GHz“ (nichts Messbares erfinden).
    let stripped = text.replacingOccurrences(of: "2,4-GHz", with: "")
    check(stripped.rangeOfCharacter(from: digits) == nil, "keine erfundene Zahl in: \(text.prefix(30))")
}
// M2: Klima und Licht gibt es jetzt, aber nur mit Sensor: der Text sagt das und verspricht nichts Weiteres (keine Regelung, keine Lampe).
check(SetupRules.herbsText.contains("Luft") && SetupRules.herbsText.contains("Licht") && SetupRules.herbsText.contains("Sensoren"), "Text nennt Luft und Licht nur mit Sensoren")
for w in ["automatisch", "regelt", "lampe", "push", "benachrichtig"] { check(!SetupRules.herbsText.lowercased().contains(w), "Text verspricht nichts Fehlendes: \(w)") }
let all = (SetupRules.herbsText + SetupRules.askText + LocalNetworkRules.deniedText + SetupRules.notFoundHints.map(\.text).joined()).lowercased()
for w in ["bluetooth", "hotspot", "ble ", "provisioning"] { check(!all.contains(w), "kein erfundenes Provisioning: \(w)") }

print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
