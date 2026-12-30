import Foundation

// Liest die Colorsets (hell/dunkel) und prüft WCAG-Kontraste: Text mind. 4,5 : 1.
// Aufruf: contrast-tests <Pfad zu Assets.xcassets>

struct RGB { var r: Double; var g: Double; var b: Double }

func parseHex(_ s: String) -> Double {
    let t = s.hasPrefix("0x") ? String(s.dropFirst(2)) : s
    return Double(Int(t, radix: 16) ?? -1) / 255
}

/// Farbe in den vier Darstellungen von iOS. „Kontrast erhöhen“ (C73) nimmt eine eigene Variante, sonst die normale Farbe.
struct Shades { var light, dark, lightHigh, darkHigh: RGB; var hasHigh: Bool }

/// Liest alle Varianten eines Colorsets; hell und dunkel sind Pflicht.
func loadColor(_ name: String, assets: String) -> Shades? {
    let path = "\(assets)/\(name).colorset/Contents.json"
    guard let data = FileManager.default.contents(atPath: path),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let colors = json["colors"] as? [[String: Any]] else { return nil }
    var found: [String: RGB] = [:]
    for entry in colors {
        guard let c = (entry["color"] as? [String: Any])?["components"] as? [String: String],
              let r = c["red"], let g = c["green"], let b = c["blue"] else { continue }
        let looks = Set((entry["appearances"] as? [[String: String]] ?? []).compactMap { $0["value"] })
        found[(looks.contains("dark") ? "dark" : "light") + (looks.contains("high") ? "High" : "")] = RGB(r: parseHex(r), g: parseHex(g), b: parseHex(b))
    }
    guard let l = found["light"], let d = found["dark"] else { return nil }
    // Reihenfolge wie iOS: Ohne eigene dunkle Variante für hohen Kontrast gilt die normale dunkle Farbe.
    return Shades(light: l, dark: d, lightHigh: found["lightHigh"] ?? l, darkHigh: found["darkHigh"] ?? d,
                  hasHigh: found["lightHigh"] != nil || found["darkHigh"] != nil)
}

/// Deckkraft je Darstellung, nur für die Kante gebraucht.
func loadAlpha(_ name: String, assets: String) -> [String: Double]? {
    guard let data = FileManager.default.contents(atPath: "\(assets)/\(name).colorset/Contents.json"),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let list = json["colors"] as? [[String: Any]] else { return nil }
    var found: [String: Double] = [:]
    for entry in list {
        guard let c = (entry["color"] as? [String: Any])?["components"] as? [String: String], let a = c["alpha"].flatMap(Double.init) else { continue }
        let looks = Set((entry["appearances"] as? [[String: String]] ?? []).compactMap { $0["value"] })
        found[(looks.contains("dark") ? "dark" : "light") + (looks.contains("high") ? "High" : "")] = a
    }
    return found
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
    ("HydroOnAccent", "HydroGreen"), ("HydroOnAccent", "HydroAlert"),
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
let graphColors = ["HydroLimit", "HydroWater", "HydroEarth", "HydroSunText", "HydroTeal", "HydroCyan", "HydroIndigo", "HydroSlate", "HydroClay", "HydroLight"]
for n in graphColors { names.insert(n) }
names.insert("HydroCard"); names.insert("HydroBackground")

var colors: [String: Shades] = [:]
for name in names.sorted() {
    if let c = loadColor(name, assets: assets) { colors[name] = c } else { check(false, "Colorset \(name) fehlt oder ist unvollständig") }
}

/// „Kontrast erhöhen“: dieselbe Grenze, und nie schwächer als ohne die Einstellung.
func checkHigh(_ fg: String, _ bg: String, min: Double) {
    guard let f = colors[fg], let b = colors[bg] else { return }
    for (look, high, normal) in [("hell", contrast(f.lightHigh, b.lightHigh), contrast(f.light, b.light)),
                                 ("dunkel", contrast(f.darkHigh, b.darkHigh), contrast(f.dark, b.dark))] {
        check(high >= min, "\(fg) auf \(bg) \(look), Kontrast erhöhen: \(String(format: "%.2f", high)) < \(min)")
        check(high >= normal - 0.005, "\(fg) auf \(bg) \(look): mit „Kontrast erhöhen“ schwächer (\(String(format: "%.2f", high)) statt \(String(format: "%.2f", normal)))")
    }
}

for (fg, bg) in pairs {
    guard let f = colors[fg], let b = colors[bg] else { continue }
    let l = contrast(f.light, b.light), d = contrast(f.dark, b.dark)
    check(l >= textMin, "\(fg) auf \(bg) hell \(String(format: "%.2f", l)) < 4,5")
    check(d >= textMin, "\(fg) auf \(bg) dunkel \(String(format: "%.2f", d)) < 4,5")
    checkHigh(fg, bg, min: textMin)
    print(String(format: "%-18@ auf %-16@ hell %5.2f  dunkel %5.2f", fg as NSString, bg as NSString, l, d))
}

for (fg, bg) in graphicPairs {
    guard let f = colors[fg], let b = colors[bg] else { continue }
    let l = contrast(f.light, b.light), d = contrast(f.dark, b.dark)
    check(l >= graphicMin, "\(fg) auf \(bg) hell \(String(format: "%.2f", l)) < 3 (Grafik)")
    check(d >= graphicMin, "\(fg) auf \(bg) dunkel \(String(format: "%.2f", d)) < 3 (Grafik)")
    checkHigh(fg, bg, min: graphicMin)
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
        checkHigh(fg, bg, min: graphicMin)
        print(String(format: "Verlauf %-12@ auf %-16@ hell %5.2f  dunkel %5.2f (Grafik)", fg as NSString, bg as NSString, l, d))
    }
}
// Bedienelemente und ihre Zustände (C73, mind. 3 : 1), Deckkraft wie im Quelltext angegeben.
let controls: [(String, String, Double, [String])] = [
    ("Zeitraum, Punkt (DotPicker)", "HydroInkSecondary", 0.8, ["HydroCard"]),
    ("Zeitraum, Pille (DotPicker)", "HydroBrand", 1, ["HydroCard"]),
    ("Schalter an", "HydroGreen", 1, ["HydroCard"]),
    ("Regler, Griffrand (RangeSlider)", "HydroBrand", 1, ["HydroCard"]),
    ("Regler, Griffrand ohne Wert", "HydroInkSecondary", 1, ["HydroCard"]),
    ("Rhythmus gewählt, Rand", "HydroBrand", 1, ["HydroCard", "HerbsPaper"]),
    ("Meldung ungelesen, Punkt", "HydroSunText", 1, ["HerbsPaper"]),
    ("Meldung ungelesen, Punkt", "HydroAlert", 1, ["HerbsPaper"]),
]
func mix(_ f: RGB, _ b: RGB, _ a: Double) -> RGB { RGB(r: f.r * a + b.r * (1 - a), g: f.g * a + b.g * (1 - a), b: f.b * a + b.b * (1 - a)) }
for (name, fg, alpha, grounds) in controls {
    for bg in grounds {
        guard let f = colors[fg], let b = colors[bg] else { check(false, "\(name): Farbe fehlt"); continue }
        let values = [(f.light, b.light), (f.dark, b.dark), (f.lightHigh, b.lightHigh), (f.darkHigh, b.darkHigh)].map { contrast(mix($0, $1, alpha), $1) }
        for (look, value) in zip(["hell", "dunkel", "hell mit Kontrast erhöhen", "dunkel mit Kontrast erhöhen"], values) {
            check(value >= graphicMin, "\(name) auf \(bg) \(look) \(String(format: "%.2f", value)) < 3 (Bedienelement)")
        }
        print("\(name) auf \(bg): " + String(format: "hell %.2f  dunkel %.2f (Bedienelement)", values[0], values[1]))
    }
}

// Karten der Werte-Seite (C79): Schrift, Ampelzeichen und Symbol auf der kräftigsten Stelle des Farbscheins, Deckkraft wie in `ValueTile`.
for tint in ["HydroWater", "HydroEarth", "HydroClay", "HydroLight", "HydroIndigo", "HydroInkSecondary"] {
    for (fg, alpha, least) in [("HydroInk", 1.0, textMin), ("HydroInkSecondary", 1, textMin), ("HydroGreen", 1, graphicMin),
                               ("HydroSunText", 1, graphicMin), ("HydroAlert", 1, graphicMin), (tint, 0.9, graphicMin)] {
        guard let t = colors[tint], let f = colors[fg], let c = colors["HydroCard"] else { check(false, "Wertekarte: Farbe fehlt"); continue }
        for (look, wash, color) in [("hell", mix(t.light, c.light, 0.15), f.light), ("dunkel", mix(t.dark, c.dark, 0.18), f.dark),
                                    ("hell, Kontrast erhöhen", mix(t.lightHigh, c.lightHigh, 0.15), f.lightHigh),
                                    ("dunkel, Kontrast erhöhen", mix(t.darkHigh, c.darkHigh, 0.18), f.darkHigh)] {
            let value = contrast(mix(color, wash, alpha), wash)
            check(value >= least, "Wertekarte \(tint): \(fg) \(look) \(String(format: "%.2f", value)) < \(least)")
        }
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

// Seitenleiste auf dem iPad (C51): weiße Schrift auf dem Farbton, der Farbton als Symbol auf der Leiste.
// Die Leiste selbst ist Systemmaterial, ihre Farbe im Simulator gemessen (iPad Pro 13", iOS 27.3): hell E8E9E3, dunkel 152C27.
if let side = colors["HerbsSidebar"] ?? loadColor("HerbsSidebar", assets: assets) {
    let white = hex(0xFFFFFF)
    check(contrast(white, side.light) >= textMin && contrast(white, side.dark) >= textMin, "Weiß auf HerbsSidebar < 4,5")
    check(contrast(side.light, hex(0xE8E9E3)) >= graphicMin && contrast(side.dark, hex(0x152C27)) >= graphicMin, "HerbsSidebar auf der Seitenleiste < 3 (Grafik)")
} else { check(false, "HerbsSidebar fehlt") }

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

// „Kontrast erhöhen“ (C77): Nebentext wird deutlich kräftiger (mind. 7 : 1), die Kante um Karten und helle Pillen sichtbar (mind. 3 : 1).
// Ohne die Einstellung ist die Kante nur Schmuck und bleibt zart. Ihre Deckkraft steht im Colorset, `loadColor` liest nur die Farbe.
if let f = colors["HydroInkSecondary"] {
    check(f.hasHigh, "HydroInkSecondary hat keine Variante für „Kontrast erhöhen“")
    for bg in ["HydroCard", "HerbsPaper", "HerbsSoft"] {
        guard let b = colors[bg] else { continue }
        for (look, high, normal) in [("hell", contrast(f.lightHigh, b.lightHigh), contrast(f.light, b.light)),
                                     ("dunkel", contrast(f.darkHigh, b.darkHigh), contrast(f.dark, b.dark))] {
            check(high >= 7 && high > normal, "Nebentext auf \(bg) \(look), Kontrast erhöhen: \(String(format: "%.2f", high)) (mind. 7 und mehr als \(String(format: "%.2f", normal)))")
            print(String(format: "Nebentext auf %-10@ %@: %.2f, mit Kontrast erhöhen %.2f", bg as NSString, look as NSString, normal, high))
        }
    }
}
if let e = loadColor("HydroEdge", assets: assets), let alpha = loadAlpha("HydroEdge", assets: assets) {
    for bg in ["HydroCard", "HerbsPaper"] {
        guard let b = colors[bg] else { continue }
        for (look, line, ground, a) in [("hell", e.lightHigh, b.lightHigh, alpha["lightHigh"] ?? 0), ("dunkel", e.darkHigh, b.darkHigh, alpha["darkHigh"] ?? 0)] {
            let value = contrast(mix(line, ground, a), ground)
            check(value >= graphicMin, "Kante auf \(bg) \(look), Kontrast erhöhen: \(String(format: "%.2f", value)) < 3")
            print(String(format: "Kante auf %-10@ %@, mit Kontrast erhöhen %.2f", bg as NSString, look as NSString, value))
        }
    }
} else { check(false, "HydroEdge fehlt") }

let own = colors.filter(\.value.hasHigh).count
print("Kontrast erhöhen: \(own) von \(colors.count) geprüften Farben haben eine eigene Variante, die übrigen bleiben gleich")
print("Kontrast-Test: \(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
