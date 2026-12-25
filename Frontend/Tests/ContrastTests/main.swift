import Foundation

// Liest die Colorsets (hell/dunkel) und prüft WCAG-Kontraste: Text mind. 4,5 : 1.
// Aufruf: contrast-tests <Pfad zu Assets.xcassets>

struct RGB { var r: Double; var g: Double; var b: Double }

func parseHex(_ s: String) -> Double {
    let t = s.hasPrefix("0x") ? String(s.dropFirst(2)) : s
    return Double(Int(t, radix: 16) ?? -1) / 255
}

/// Liefert (hell, dunkel) eines Colorsets.
func loadColor(_ name: String, assets: String) -> (light: RGB, dark: RGB)? {
    let path = "\(assets)/\(name).colorset/Contents.json"
    guard let data = FileManager.default.contents(atPath: path),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let colors = json["colors"] as? [[String: Any]] else { return nil }
    var light: RGB?, dark: RGB?
    for entry in colors {
        guard let c = (entry["color"] as? [String: Any])?["components"] as? [String: String],
              let r = c["red"], let g = c["green"], let b = c["blue"] else { continue }
        let rgb = RGB(r: parseHex(r), g: parseHex(g), b: parseHex(b))
        let isDark = (entry["appearances"] as? [[String: String]])?.contains { $0["value"] == "dark" } ?? false
        if isDark { dark = rgb } else { light = rgb }
    }
    guard let l = light, let d = dark else { return nil }
    return (l, d)
}

func luminance(_ c: RGB) -> Double {
    func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
}

func contrast(_ a: RGB, _ b: RGB) -> Double {
    let (hi, lo) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
    return (hi + 0.05) / (lo + 0.05)
}

let assets = CommandLine.arguments.dropFirst().first ?? ""
var checks = 0, failures = 0

func check(_ ok: Bool, _ text: String) {
    checks += 1
    if !ok { failures += 1; print("FEHLER: \(text)") }
}

// Mindestkontrast jeder Farbe: Text 4,5 : 1.
let textMin = 4.5

/// (Vordergrund, Hintergrund) – alle als Text oder Symbol verwendet.
let pairs: [(String, String)] = [
    ("HydroInk", "HydroBackground"), ("HydroInk", "HydroCard"),
    ("HydroInkSecondary", "HydroBackground"), ("HydroInkSecondary", "HydroCard"),
    ("HydroGreen", "HydroBackground"), ("HydroGreen", "HydroCard"),
    ("HydroWater", "HydroBackground"), ("HydroWater", "HydroCard"),
    ("HydroEarth", "HydroBackground"), ("HydroEarth", "HydroCard"),
    ("HydroSunText", "HydroBackground"), ("HydroSunText", "HydroCard"),
    ("HydroAlert", "HydroBackground"), ("HydroAlert", "HydroCard"),
    // Text auf gefüllten Flächen (Knöpfe)
    ("HydroOnAccent", "HydroBrand"), ("HydroOnAccent", "HydroWater"),
    // Marke (C57) als Symbol, Auswahl und Knopf auf jedem Grund
    ("HydroBrand", "HerbsPaper"), ("HydroBrand", "HydroBackground"), ("HydroBrand", "HydroCard"), ("HydroBrand", "HerbsSoft"),
    // Ampel als Fläche mit Schrift: gut, Achtung, handeln (als Schrift stehen sie oben und beim Papier)
    ("HydroOnAccent", "HydroGreen"), ("HydroOnSun", "HydroSun"), ("HydroOnAccent", "HydroAlert"),
    // Statusfarben (C08) auch auf dem Papier-Hintergrund (Einrichtung, Einstellungen)
    ("HydroGreen", "HerbsPaper"), ("HydroSunText", "HerbsPaper"), ("HydroAlert", "HerbsPaper"), ("HydroWater", "HerbsPaper"),
    // Herbs: Text auf Grün-Flächen, Creme-Button, Papier-Hintergrund
    ("HerbsCream", "HerbsGreen"), ("HerbsCream", "HerbsGreenDeep"), ("HerbsCreamInk", "HerbsCream"),
    ("HydroInk", "HerbsPaper"), ("HydroInkSecondary", "HerbsPaper"), ("HydroInk", "HerbsSoft"), ("HydroInkSecondary", "HerbsSoft"),
    // PlantHero-Sticker (Symbol auf gefülltem Kreis): „unbekannt“ grau; Tropfen (Wasser) und Warndreieck (Sonne) sind oben abgedeckt
    ("HydroOnAccent", "HydroInkSecondary"),
]
/// Grafik (WCAG 1.4.11): mindestens 3 : 1. Ampel als Symbol auf der leisen Pille.
let graphicPairs: [(String, String)] = [("HydroGreen", "HerbsSoft"), ("HydroSunText", "HerbsSoft"), ("HydroAlert", "HerbsSoft")]
let graphicMin = 3.0

var names = Set<String>()
for (a, b) in pairs + graphicPairs { names.insert(a); names.insert(b) }
names.insert("HydroSun"); names.insert("AccentColor")
// Verlauf (N2e/A5): Grenzlinien und Kurven sind Grafik (WCAG 1.4.11, mind. 3 : 1) auf der Karte.
let graphColors = ["HydroLimit", "HydroWater", "HydroEarth", "HydroSunText", "HydroTeal", "HydroCyan", "HydroIndigo", "HydroSlate", "HydroClay"]
for n in graphColors { names.insert(n) }
names.insert("HydroCard"); names.insert("HydroBackground")

var colors: [String: (light: RGB, dark: RGB)] = [:]
for name in names.sorted() {
    if let c = loadColor(name, assets: assets) { colors[name] = c } else { check(false, "Colorset \(name) fehlt oder ist unvollständig") }
}

for (fg, bg) in pairs {
    guard let f = colors[fg], let b = colors[bg] else { continue }
    let l = contrast(f.light, b.light), d = contrast(f.dark, b.dark)
    check(l >= textMin, "\(fg) auf \(bg) hell \(String(format: "%.2f", l)) < 4,5")
    check(d >= textMin, "\(fg) auf \(bg) dunkel \(String(format: "%.2f", d)) < 4,5")
    print(String(format: "%-18@ auf %-16@ hell %5.2f  dunkel %5.2f", fg as NSString, bg as NSString, l, d))
}

for (fg, bg) in graphicPairs {
    guard let f = colors[fg], let b = colors[bg] else { continue }
    let l = contrast(f.light, b.light), d = contrast(f.dark, b.dark)
    check(l >= graphicMin, "\(fg) auf \(bg) hell \(String(format: "%.2f", l)) < 3 (Grafik)")
    check(d >= graphicMin, "\(fg) auf \(bg) dunkel \(String(format: "%.2f", d)) < 3 (Grafik)")
    print(String(format: "%-18@ auf %-16@ hell %5.2f  dunkel %5.2f (Grafik)", fg as NSString, bg as NSString, l, d))
}

// Quelltext (C08): Systemfarben wie `.orange` haben auf Weiß nur etwa 2 : 1. Status immer über `HydroColors`.
if CommandLine.arguments.count > 2 {
    let root = CommandLine.arguments[2]
    let systemColor = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\])])(Color)?\.(orange|red|green|yellow|blue|gray|brown)(?![A-Za-z0-9_(])"#)
    var files = 0
    for case let path as String in FileManager.default.enumerator(atPath: root)! where path.hasSuffix(".swift") {
        guard let source = try? String(contentsOfFile: "\(root)/\(path)", encoding: .utf8) else { continue }
        files += 1
        for (number, line) in source.components(separatedBy: "\n").enumerated() {
            let code = line.components(separatedBy: "//")[0]
            let hit = systemColor.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil
            check(!hit, "\(path):\(number + 1): Systemfarbe statt HydroColors")
        }
    }
    check(files > 50, "Quelltext gefunden (\(files) Dateien)")
} else { check(false, "Aufruf ohne Quelltextpfad") }

// Verlauf: jede Kurven- und Grenzfarbe auf Karte (Diagramm) und Hintergrund (Einfache Ansicht).
for fg in graphColors {
    for bg in ["HydroCard", "HydroBackground"] {
        guard let f = colors[fg], let b = colors[bg] else { continue }
        let l = contrast(f.light, b.light), d = contrast(f.dark, b.dark)
        check(l >= graphicMin, "Verlauf \(fg) auf \(bg) hell \(String(format: "%.2f", l)) < 3 (Grafik)")
        check(d >= graphicMin, "Verlauf \(fg) auf \(bg) dunkel \(String(format: "%.2f", d)) < 3 (Grafik)")
        print(String(format: "Verlauf %-12@ auf %-16@ hell %5.2f  dunkel %5.2f (Grafik)", fg as NSString, bg as NSString, l, d))
    }
}
// PlantHero (Startbühne, H11d): Konturfarbe der Zeichnung auf den im Code festen Blatt-/Topffarben (Grafik mind. 3 : 1)
// und HydroInk (Schriftzug „Herbs“) auf dem oberen Ende des Zustandsverlaufs (Text 4,5 : 1). Werte wie in `PlantHero.Look`.
func hex(_ v: UInt32) -> RGB { RGB(r: Double(v >> 16 & 255) / 255, g: Double(v >> 8 & 255) / 255, b: Double(v & 255) / 255) }
let lineLight = hex(0x14301F), lineDark = hex(0x08170F)
let heroFills: [(String, UInt32, UInt32)] = [
    ("Blatt gut", 0x2E8A4A, 0x2E8A4A), ("Blatt gut hell", 0x4CAF60, 0x4CAF60), ("Blatt warm", 0xA68E3E, 0xA68E3E),
    ("Blatt unbekannt", 0x8B9990, 0x8B9990), ("Topf", 0xC9805A, 0xB8683F), ("Band", 0xCDE9DA, 0x5FA88A),
]
for (name, l, d) in heroFills {
    let cl = contrast(lineLight, hex(l)), cd = contrast(lineDark, hex(d))
    check(cl >= graphicMin, "Kontur auf \(name) hell \(String(format: "%.2f", cl)) < 3")
    check(cd >= graphicMin, "Kontur auf \(name) dunkel \(String(format: "%.2f", cd)) < 3")
    print(String(format: "Kontur auf %-14@ hell %5.2f  dunkel %5.2f (Grafik)", name as NSString, cl, cd))
}
let skyTops: [(String, UInt32, UInt32)] = [("gut", 0xCFE5D0, 0x245640), ("Hinweis", 0xF0D99A, 0x4A4420), ("handeln", 0xF0BFA6, 0x5A2E24), ("unbekannt", 0xDFE3DC, 0x2A3A33)]
if let ink = colors["HydroInk"] ?? loadColor("HydroInk", assets: assets) {
    for (name, l, d) in skyTops {
        let cl = contrast(ink.light, hex(l)), cd = contrast(ink.dark, hex(d))
        check(cl >= textMin, "HydroInk auf Verlauf \(name) hell \(String(format: "%.2f", cl)) < 4,5")
        check(cd >= textMin, "HydroInk auf Verlauf \(name) dunkel \(String(format: "%.2f", cd)) < 4,5")
        print(String(format: "HydroInk auf Verlauf %-10@ hell %5.2f  dunkel %5.2f", name as NSString, cl, cd))
    }
}

// Das helle Gelb als Fläche taugt nicht als Text; es darf nirgends als Textpaar stehen.
check(!pairs.contains { $0.0 == "HydroSun" }, "HydroSun darf nicht als Textfarbe geprüft/verwendet werden (HydroSunText nutzen)")
// Akzentfarbe = Marke; „gut“ ist eine eigene Farbe, sonst sähe der Zustand aus wie Schrift.
func same(_ a: RGB, _ b: RGB) -> Bool { a.r == b.r && a.g == b.g && a.b == b.b }
if let a = colors["AccentColor"], let m = colors["HydroBrand"], let g = colors["HydroGreen"] {
    check(same(a.light, m.light) && same(a.dark, m.dark), "AccentColor weicht von HydroBrand ab")
    check(!same(g.light, m.light) && !same(g.dark, m.dark), "HydroGreen („gut“) und HydroBrand sind dieselbe Farbe")
}
// Noahs Vorgabe (C57): Grün #183A2A und Sand #FFFBF2.
if let m = colors["HydroBrand"], let p = colors["HerbsPaper"], let c = colors["HydroCard"] {
    check(same(m.light, hex(0x183A2A)) && same(c.dark, hex(0x183A2A)), "Markengrün ist nicht #183A2A")
    check(same(p.light, hex(0xFFFBF2)) && same(m.dark, hex(0xFFFBF2)), "Sand ist nicht #FFFBF2")
}

print("Kontrast-Test: \(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
