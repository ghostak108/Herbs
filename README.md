<div align="center">

# 🌿 Herbs

**Eine vollautomatische Hydroponik-Anlage für Küchenkräuter – mit ESP32-Steuerung und nativer App für iPhone und Mac.**

*A fully automatic hydroponic herb garden with ESP32 control and a native SwiftUI app for iPhone and Mac.*

![Status](https://img.shields.io/badge/Status-in%20Entwicklung-2ea44f?style=for-the-badge)
![Plattform](https://img.shields.io/badge/iOS%2017%2B%20%C2%B7%20macOS%2014%2B-000000?style=for-the-badge&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/SwiftUI-F05138?style=for-the-badge&logo=swift&logoColor=white)
![ESP32](https://img.shields.io/badge/ESP32-E7352C?style=for-the-badge&logo=espressif&logoColor=white)

**🌱 Laufendes Projekt – ich arbeite aktiv daran. Dieses Repo wird regelmäßig mit dem neuesten Stand aktualisiert.**

*Letztes Update: 18. Dezember 2026*

</div>

---

## Die Idee

Herbs ist ein kleiner Turm auf einem Wassertank, in dem Küchenkräuter ohne Erde wachsen. Eine **Pumpe** wälzt das Nährwasser um, eine **Dosierpumpe** gibt Dünger nach, und **Sensoren** messen Nährstoffgehalt, pH-Wert, Temperatur und Licht.

Der Anspruch dahinter: Die Anlage soll so einfach sein, dass man sie **ohne Vorwissen** bedienen kann, und gleichzeitig offen genug, dass Tüftler im **Entwicklermodus** alle Rohwerte sehen und eigenen Dünger fahren können.

Entscheidungen, die das Projekt prägen:

- **Vollautomatisch:** Zeitpläne und Düngeregelung laufen **auf dem ESP32**, also auch dann, wenn die App aus ist.
- **Lokal statt Cloud:** Die App spricht direkt mit dem Gerät im Heimnetz (`hydro.local`). Kein Konto, kein Cloud-Zwang.
- **Sicherheit in der Firmware:** Dosiergrenzen werden auf dem Gerät erzwungen, nicht nur in der App.
- **Ultra-Budget-Hardware:** 5 V über USB-C, Gesamtkosten grob 40–80 €. Alle Teile werden selbst 3D-gedruckt, nur Schläuche und Elektronik werden gekauft.

## Wo steht das Projekt?

| Bereich | Stand | Details |
|---|---|---|
| 📱 **iOS-/macOS-App** | 🟢 weit fortgeschritten | läuft gegen einen Mock, Qualitätsrunde (Plan Q) läuft |
| 🔌 **API-Vertrag App ↔ ESP32** | 🟢 v1.2 steht | [docs/API.md](docs/API.md) |
| ⚡ **Elektronik-Entwurf** | 🟡 Entwurf, ungeprüft | [Schaltbild](hardware/Elektrik-Architektur.drawio) · [Stückliste](hardware/Stueckliste.csv) · [docs/HARDWARE.md](docs/HARDWARE.md) |
| 🧩 **CAD (Onshape)** | 🟡 erste Teile | [FeatureScript/](FeatureScript/) |
| 🧠 **ESP32-Firmware** | ⚪ geplant, noch nicht begonnen | [docs/FIRMWARE-WORKFLOW.md](docs/FIRMWARE-WORKFLOW.md) |
| 💧 **Aufbau und Test mit Wasser** | ⚪ wartet auf die Hardware | [ROADMAP.md](ROADMAP.md) |

> **Ehrlich gesagt:** Die App wurde bewusst *vor* der Hardware gebaut und läuft aktuell gegen ein simuliertes Gerät. Hardwarewerte (Pumpenstrom, Förderrate, Pinbelegung) sind noch **Annahmen**, keine Messwerte. Das steht auch so in der Doku.

## Die App

<div align="center">
<img src="assets/01-start.png" width="260" alt="Start-Bühne der Herbs-App">
&nbsp;
<img src="assets/02-pflege.png" width="260" alt="Pflege: Wasser, automatische Düngung, Zeitplan">
&nbsp;
<img src="assets/03-verlauf.png" width="260" alt="Verlauf der Nährstoffe und Wassertemperatur">

*Screenshots vom iPhone-18-Pro-Simulator, aktuell mit simulierten Daten (Mock-Gerät).*
</div>

Native **SwiftUI**-App für iPhone und Mac, ohne Fremdpakete.

- **Zwei Modi:** Standardansicht für jedermann, freundlich und ohne Fachbegriffe. Der **Entwicklermodus** zeigt Rohwerte, Diagnose und Zusatzfunktionen.
- **Start-Bühne** mit Zustandsverlauf, die auf einen Blick zeigt, ob es der Pflanze gut geht.
- **Pflege:** Umwälz-Zyklen, automatische Düngung mit pH-Schutz, Kalibrierung.
- **Verläufe** mit Swift Charts und Downsampling (LTTB) für flüssige Diagramme auch bei langen Zeiträumen.
- **Ereignisse und Meldungen** in einfacher Sprache.
- **Verbindung:** Bonjour-Suche, REST und WebSocket, Kopplung per PIN mit Bearer-Token im Schlüsselbund.
- **Barrierefreiheit:** Dunkelmodus, größte Dynamic-Type-Stufe, geprüfte Kontraste.

## Architektur

```mermaid
flowchart LR
    subgraph Phone["iPhone / Mac"]
        App["SwiftUI-App<br/>Views · Models · Client"]
    end
    subgraph Device["Herbs-Gerät"]
        ESP["ESP32<br/>Zeitpläne · Regelung · Sicherheit"]
        Sens["Sensoren<br/>EC · pH · Temperatur · Licht"]
        Pumps["Pumpen<br/>Umwälzung · Dosierung"]
    end
    App <-->|"REST + WebSocket (JSON)<br/>hydro.local · PIN → Token"| ESP
    Sens --> ESP
    ESP --> Pumps
```

Die App greift ausschließlich über das Protokoll `DeviceClient` auf das Gerät zu. Dadurch lassen sich Mock und echter `ESP32Client` austauschen. Das Datenformat ist in [docs/API.md](docs/API.md) festgelegt, und die Beispiele unter [Frontend/Fixtures/](Frontend/Fixtures/) dienen später auch der Firmware als Referenz.

## Repository-Struktur

```text
Herbs/
├── Frontend/
│   ├── HydroApp/      Xcode-Projekt (SwiftUI, iOS 17+ / macOS 14+)
│   ├── Fixtures/      JSON-Beispiele für den Datenvertrag
│   ├── Tests/         Testskripte (swiftc, ohne Test-Target)
│   ├── Design/        Entwürfe und Referenzbilder
│   └── Tools/         Generator für das App-Icon
├── FeatureScript/     Onshape-Bauteile (Pumpenhalterung, Gehäuse)
├── hardware/          Schaltbild (draw.io) und Stückliste
├── docs/              API-Vertrag, Hardware, Firmware-Plan
└── ROADMAP.md         Was fertig ist und was als Nächstes kommt
```

## Ausprobieren

Voraussetzung: Mac mit aktuellem Xcode.

```bash
git clone https://github.com/ghostak108/Herbs.git
cd Herbs/Frontend/HydroApp
open HydroApp.xcodeproj
```

Die App startet standardmäßig mit dem **Mock-Gerät**, es ist also keine Hardware nötig.

Tests ausführen (reine Logik, ohne Simulator):

```bash
cd Frontend/Tests
./run-decode-tests.sh
./run-autodosing-tests.sh
```

Es gibt 12 Testskripte mit insgesamt über 1.200 Prüfungen. Sie decken Decodierung der API, Regelkreis der Düngung, Kontraste, Verläufe und Netzwerkschicht ab.

## Roadmap

Kurzfassung, Details in [ROADMAP.md](ROADMAP.md):

- [x] API-Vertrag v1 bis v1.2
- [x] App-Grundgerüst mit Mock, Dashboard, Verlauf, Steuerung, Einstellungen
- [x] Neues Design „Herbs“ mit Willkommensseiten und Start-Bühne
- [ ] Qualitätsrunde der App (läuft)
- [ ] Hardware bestellen und vermessen
- [ ] ESP32-Firmware
- [ ] Erster Aufbau und Test mit Wasser
- [ ] Test mit Dünger und Dauerbetrieb

## Über das Projekt

Ich studiere Mikrosystemtechnik und baue Herbs als Projekt, in dem Elektronik, Mechanik und Software zusammenkommen. Das Repo zeigt den laufenden Stand, auch die offenen Stellen.

## Lizenz

Der Quelltext ist zur Ansicht veröffentlicht. **Alle Rechte vorbehalten**, siehe [LICENSE](LICENSE). Wenn du etwas davon verwenden möchtest, frag mich gern vorher.
