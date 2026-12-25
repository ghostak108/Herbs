<div align="center">

# 🌿 Herbs

**Eine vollautomatische Hydroponik-Anlage für Küchenkräuter – mit ESP32-Steuerung und nativer App für iPhone und Mac.**

*A fully automatic hydroponic herb garden with ESP32 control and a native SwiftUI app for iPhone and Mac.*

![Status](https://img.shields.io/badge/Status-in%20Entwicklung-2ea44f?style=for-the-badge)
![Plattform](https://img.shields.io/badge/iOS%2026%2B%20%C2%B7%20macOS%2026%2B-000000?style=for-the-badge&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/SwiftUI-F05138?style=for-the-badge&logo=swift&logoColor=white)
![ESP32](https://img.shields.io/badge/ESP32-E7352C?style=for-the-badge&logo=espressif&logoColor=white)

**🌱 Laufendes Projekt – ich arbeite aktiv daran. Dieses Repo wird regelmäßig mit dem neuesten Stand aktualisiert.**

*Letztes Update: 25. Dezember 2026*

</div>

---

## Die Idee

Herbs ist ein kleiner Turm auf einem Wassertank, in dem Küchenkräuter ohne Erde wachsen. Eine **Pumpe** wälzt das Nährwasser um, eine **Dosierpumpe** gibt Dünger nach, und **Sensoren** messen Nährstoffgehalt, pH-Wert, Temperatur und Licht.

Der Anspruch dahinter: Die Anlage soll so einfach sein, dass man sie **ohne Vorwissen** bedienen kann, und gleichzeitig offen genug, dass Tüftler im **Entwicklermodus** alle Rohwerte sehen und eigenen Dünger fahren können.

Entscheidungen, die das Projekt prägen:

- **Vollautomatisch:** Zeitpläne und Düngeregelung laufen **auf dem ESP32**, also auch dann, wenn die App aus ist.
- **Lokal statt Cloud:** Die App spricht direkt mit dem Gerät im Heimnetz (`hydro.local`). Kein Konto, kein Cloud-Zwang.
- **Sicherheit in der Firmware:** Dosiergrenzen werden auf dem Gerät erzwungen, nicht nur in der App.
- **Günstige Hardware:** 5 V aus einem fertigen Netzteil und gängige Einzelteile, Preise in der [Stückliste](hardware/Stueckliste.csv). Die Mechanik wird selbst 3D-gedruckt, nur Schläuche und Elektronik werden gekauft.

## Wo steht das Projekt?

| Bereich | Stand | Details |
|---|---|---|
| 📱 **iOS-/macOS-App** | 🟢 weit fortgeschritten | alle Bildschirme stehen, neues Design fast fertig, auf dem iPhone gegen ein Fake-Gerät im WLAN getestet, noch nie mit der echten Anlage verbunden |
| 🔌 **API-Vertrag App ↔ ESP32** | 🟢 v1.5 steht, Verhalten in Störfällen festgelegt | [docs/API.md](docs/API.md) |
| ⚡ **Elektronik-Entwurf** | 🟡 Pins und Teile gegen Datenblätter geprüft, noch nichts aufgebaut | [Schaltbild](hardware/Elektrik-Architektur.drawio) · [Stückliste](hardware/Stueckliste.csv) · [docs/HARDWARE.md](docs/HARDWARE.md) |
| 🧩 **CAD und 3D-Druck** | 🟡 erster Turm gedruckt, neuer Tank und Elektronikbox in Planung | [FeatureScript/](FeatureScript/) (ältere Entwürfe) |
| 🧠 **ESP32-Firmware** | 🟡 begonnen: Zeitpläne, Einstellungen, Alarme und Dosierlogik, 137 Tests am Mac, noch nicht auf dem Board | [docs/FIRMWARE-WORKFLOW.md](docs/FIRMWARE-WORKFLOW.md) |
| 💧 **Aufbau und Test mit Wasser** | ⚪ wartet auf die Hardware | [ROADMAP.md](ROADMAP.md) |

> **Ehrlich gesagt:** Die App wurde bewusst *vor* der Hardware gebaut und läuft aktuell gegen ein simuliertes Gerät. Hardwarewerte stammen aus Datenblättern, Rechnungen oder sind **Annahmen**. Gemessen ist noch nichts. Das steht auch so in der Doku.

## Die App

<div align="center">
<img src="assets/01-start.png" width="230" alt="Start-Bühne der Herbs-App">
<img src="assets/02-pflege.png" width="230" alt="Pflege: Wasser, automatische Düngung, Zeitplan">
<img src="assets/03-verlauf.png" width="230" alt="Verlauf der Nährstoffe und Wassertemperatur">
<br><br>
<img src="assets/04-meldungen.png" width="230" alt="Meldungen in einfacher Sprache">
<img src="assets/05-start-dunkel.png" width="230" alt="Start-Bühne im Dunkelmodus">
<img src="assets/06-pflege-dunkel.png" width="230" alt="Pflege im Dunkelmodus">

*Start · Pflege · Verlauf · Meldungen · Dunkelmodus. Screenshots vom iPhone-18-Pro-Simulator, aktuell mit simulierten Daten (Mock-Gerät).*
</div>

Native **SwiftUI**-App für iPhone und Mac, ohne Fremdpakete.

- **Zwei Modi:** Standardansicht für jedermann, freundlich und ohne Fachbegriffe. Der **Entwicklermodus** zeigt Rohwerte, Diagnose und Zusatzfunktionen.
- **Start-Bühne** mit Zustandsverlauf, die auf einen Blick zeigt, ob es der Pflanze gut geht.
- **Pflege:** drei Karten mit Ampel und einem Satz, Umwälz-Zyklen, automatische Düngung mit pH-Schutz, Kalibrierung.
- **Klima und Licht:** Karten „Luft“ (Temperatur, Feuchte) und „Licht“ mit Verlaufskurven, sichtbar nur, wenn das Gerät den Sensor meldet.
- **Verläufe** mit Swift Charts über 1, 7 oder 30 Tage und Downsampling (LTTB) für flüssige Diagramme auch bei langen Zeiträumen.
- **Meldungen und Hilfe** in einfacher Sprache, die Hilfe mit Suche und erklärten Begriffen.
- **Ehrliche Anzeige:** Veraltete oder unlesbare Messwerte erscheinen nie als „live“. Auf dem Startbildschirm steht dann „zuletzt genug“ statt eines grünen Hakens.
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

### Hardware-Entwurf (5 V)

```mermaid
flowchart TB
    PSU["Netzteil mit Hohlstecker<br/>5 V · mind. 3 A"] --> FUSE["Sicherung"] --> RAIL["5-V-Schiene<br/>Elko 470 µF · gemeinsame Masse"]
    RAIL --> ESP["ESP32 DevKit"]
    RAIL --> M1["MOSFET 1<br/>+ Freilaufdiode"]
    RAIL --> M2["MOSFET 2<br/>+ Freilaufdiode"]
    ESP -->|GPIO25| M1 --> P1["Tauchpumpe<br/>Umwälzung"]
    ESP -->|GPIO26| M2 --> P2["Peristaltikpumpe<br/>Dünger"]
    ESP <-->|"I²C · GPIO21/22"| AIR["Luft: BME280<br/>Licht: BH1750 (optional)"]
    ESP <-->|"1-Wire · GPIO4"| WT["Wassertemperatur<br/>DS18B20"]
    ESP <-->|"ADC · GPIO35"| EC["EC/TDS-Sensor"]
    ESP <-->|"GPIO34"| FL["Füllstand<br/>Schwimmerschalter"]
```

> Pinbelegung und Bauteile sind gegen Datenblätter geprüft, aber noch **nicht aufgebaut und nicht gemessen**. Das Schaltbild (V5) ist teilweise überholt, es gilt der Text. Details und Sicherheits-Checkliste: [docs/HARDWARE.md](docs/HARDWARE.md).

### Sicherheitskonzept

Festgelegt im Datenvertrag, die Umsetzung in der Firmware folgt:

- **Ausfälle:** Ohne WLAN läuft der Pumpen-Zeitplan im Gerät weiter. Fehlt die Uhrzeit, gilt ein Notrhythmus (15 min an, 75 min aus). Dauert der WLAN-Ausfall länger als 10 min oder fehlt die Uhrzeit, wird nicht automatisch gedüngt.
- **Harte Dosiergrenzen in der Firmware**, nicht nur in der App. Dazu Grenzen je Stunde und Tag und ein pH-Schutz für die automatische Düngung.
- **Trockenlaufschutz** über den Schwimmerschalter hat Vorrang vor „Pumpe an“.
- **Kopplung per PIN**, danach Bearer-Token. Keine Standardpasswörter.

### Datenvertrag (Auszug)

Alles läuft über einen versionierten JSON-Vertrag ([docs/API.md](docs/API.md)). Beispiel `GET /api/v1/state`, hier gekürzt:

```json
{
  "measurements": { "water_temp_C": 21.0, "ec_mS_cm": 1.62, "ph": null, "level_pct": 78 },
  "sensor_status": { "ec_mS_cm": "ok", "ph": "not_installed" },
  "actuators": {
    "circulation": { "on": true, "mode": "auto", "reason": "schedule" },
    "dosing": { "state": "idle", "dosed_today_ml": 6.0, "calibrated": true }
  }
}
```

Fehlende Sensoren stehen als `null` mit Status `not_installed`, die App kommt damit zurecht. Unbekannte Felder und Codes dürfen sie nicht abstürzen lassen.

### Tech-Stack

| Ebene | Technik |
|---|---|
| App | Swift, SwiftUI, Swift Charts, Bonjour (`NWBrowser`), `URLSession` (REST und WebSocket), Schlüsselbund |
| Gerät | ESP32 (WLAN), Firmware mit Arduino und PlatformIO in Arbeit |
| CAD | 3D-Druck in PETG, ältere Entwürfe in Onshape (FeatureScript) |
| Elektronik | draw.io (Blockschaltbild), Lochraster-Aufbau |
| Qualität | 20 Testskripte (`swiftc`) inklusive Layout-Regeln und Kontrastprüfung |

### App-Aufbau

Rund 130 Swift-Dateien und etwa 18.000 Zeilen, nach Funktion sortiert:

```text
HydroApp/
├── App/          Verbindung, Modus, Navigation
├── Client/       DeviceClient, Mock- und ESP32-Client, Bonjour, Token-Speicher
├── Models/       Codable-Modelle des Datenvertrags
└── Views/        Home · Care · History · Messages · Settings · Welcome · Shared (Designsystem)
```

## Repository-Struktur

```text
Herbs/
├── Frontend/
│   ├── HydroApp/      Xcode-Projekt (SwiftUI, iOS 26+ / macOS 26+)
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

Es gibt 20 Testskripte mit insgesamt über 4.800 Prüfungen, dazu gut 18.000 Kontrastprüfungen und gut 4.000 durchgerechnete Fälle für das Einrasten der Startseite. Sie decken Decodierung der API, Regelkreis der Düngung, Kontraste, Verläufe, Verbindung und Netzwerkschicht ab.

Mit `./run-fake-device.sh` startet ein Fake-Gerät im WLAN, mit dem sich die App auf einem echten iPhone testen lässt, auch bei gestörter Verbindung.

## Roadmap

Kurzfassung, Details in [ROADMAP.md](ROADMAP.md):

- [x] API-Vertrag v1 bis v1.5
- [x] App-Grundgerüst mit Mock, Dashboard, Verlauf, Steuerung, Einstellungen
- [x] Neues Design „Herbs“ mit Willkommensseiten und Start-Bühne
- [ ] Qualitätsrunde der App (läuft)
- [ ] Hardware vervollständigen und vermessen
- [ ] ESP32-Firmware (begonnen)
- [ ] Erster Aufbau und Test mit Wasser
- [ ] Test mit Dünger und Dauerbetrieb

## Über das Projekt

Ich studiere Mikrosystemtechnik und baue Herbs als Projekt, in dem Elektronik, Mechanik und Software zusammenkommen. Das Repo zeigt den laufenden Stand, auch die offenen Stellen.

## Lizenz

Der Quelltext ist zur Ansicht veröffentlicht. **Alle Rechte vorbehalten**, siehe [LICENSE](LICENSE). Wenn du etwas davon verwenden möchtest, frag mich gern vorher.
