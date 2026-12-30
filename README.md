# 🌿 Herbs

Ich baue eine Hydroponik-Anlage für Küchenkräuter. Sie sieht aus wie eine runde Tischleuchte: fünf Kräuter um eine Säule, der Wassertank im Sockel, das Licht im Schirm. Die Kräuter wachsen ohne Erde, ein ESP32 kümmert sich um Pumpe und Dünger und auf dem iPhone sehe ich, wie es den Pflanzen geht.

Das Projekt läuft noch. Die App ist schon weit, die Elektronik ist geplant, aber noch nicht aufgebaut. Was genau fertig ist und was nicht, steht weiter unten.

*Short version: a hydroponic herb lamp for five plants with an ESP32 and a native SwiftUI app for iPhone and Mac. Work in progress, docs are in German.*

Letztes Update: 30. Dezember 2026

<div align="center">
<img src="assets/01-start.png" width="230" alt="Startseite der App: Pflanze und der Satz „Deinen Kräutern geht es gut“">
<img src="assets/02-werte.png" width="230" alt="Alle Werte: Wasser, Nährstoffe, Wassertemperatur, Luft">
<img src="assets/03-pflege.png" width="230" alt="Pflege: Wasser, Düngen, Zeitplan">
</div>

## Worum es geht

Die Anlage soll von selbst laufen. Eine Pumpe wälzt das Wasser um, eine zweite gibt Dünger dazu und Sensoren messen Nährstoffe, Temperatur, Licht und wie voll der Tank ist.

Ein paar Sachen waren mir von Anfang an wichtig:

- **Man braucht kein Vorwissen.** Die App sagt „Wasser nachfüllen“ und nicht „EC 1,4 mS/cm“. Wer die Zahlen trotzdem will, schaltet den Entwicklermodus an.
- **Es läuft auch ohne App.** Zeitpläne und Düngung sollen auf dem ESP32 laufen. Ob mein Handy an ist, darf den Kräutern egal sein.
- **Keine Cloud, kein Konto.** Die App redet im WLAN direkt mit dem Gerät.
- **Die Sicherheit sitzt im Gerät.** Eine Pumpe, die nicht mehr ausgeht, ist blöd. Deshalb setzt die Firmware die Grenzen und nicht nur die App.
- **Es soll bezahlbar bleiben.** Normale Einzelteile, 5 V, der Rest kommt aus dem 3D-Drucker. Was die Teile kosten, steht in der [Stückliste](hardware/Stueckliste.csv).

## Was schon geht und was nicht

| | Stand |
|---|---|
| **App** | Alle Bildschirme stehen und sie läuft auf meinem iPhone. Bisher aber nur mit einem simulierten Gerät, mit der echten Anlage war sie noch nie verbunden. |
| **Schnittstelle** | Version 1.5 steht, auch was bei Ausfällen passieren soll: [docs/API.md](docs/API.md) |
| **Elektronik** | Schaltplan, Lochraster-Plan und Teileliste sind fertig. Gelötet und gemessen ist noch nichts: [docs/HARDWARE.md](docs/HARDWARE.md) |
| **3D-Druck** | Mit einem kleinen Turm habe ich angefangen, jetzt wird es die Leuchte. Sie ist fertig konstruiert, gerade drucke ich die ersten Passproben. Mit Wasser getestet ist noch nichts. |
| **Firmware** | Zeitpläne, Alarme und die Dosierlogik sind geschrieben und am Mac getestet. Auf dem Board lief davon noch nichts: [docs/FIRMWARE-WORKFLOW.md](docs/FIRMWARE-WORKFLOW.md) |
| **Mit Wasser** | Kommt, sobald die Hardware da ist. |

Ich habe die App absichtlich vor der Hardware gebaut. Der Nachteil: Viele Zahlen kommen noch aus Datenblättern oder sind gerechnet. In der Doku steht deshalb immer dabei, woher ein Wert kommt.

## Die App

Geschrieben in SwiftUI für iPhone und Mac, ohne fremde Pakete. Auf dem iPad läuft sie auch.

<div align="center">
<img src="assets/04-verlauf.png" width="230" alt="Verlauf von Nährstoffen und Wassertemperatur">
<img src="assets/05-meldungen.png" width="230" alt="Meldungen: Alles ruhig">
<img src="assets/06-kraeuter.png" width="230" alt="Meine Kräuter: Basilikum, Pfefferminze, Thymian">
<br><br>
<img src="assets/07-start-dunkel.png" width="230" alt="Startseite im Dunkelmodus">
<img src="assets/08-pflege-dunkel.png" width="230" alt="Pflege im Dunkelmodus">
</div>

- **Start:** Die Pflanze zeigt, wie es den Kräutern geht. Fehlt Wasser, lässt sie die Blätter hängen. Wischt man hoch, kommen alle Werte.
- **Pflege:** Pumpe an und aus, Düngen und der Zeitplan. Pro Karte ein Zeichen und ein Satz.
- **Verlauf:** Kurven über 1, 7 oder 30 Tage.
- **Meldungen:** Was los war und was man tun kann. Dazu gibt es eine Hilfe mit Suche.
- **Meine Kräuter:** Was gerade wächst und seit wann.
- **Entwicklermodus:** Rohwerte, Diagramme und Steuerung für alle, die es genau wissen wollen.

Eine Regel zieht sich durch die ganze App: **Ein alter Wert darf nie so aussehen, als wäre er gerade gemessen.** Ist die Verbindung weg, steht da „zuletzt genug“ und kein grüner Haken.

### Neu: das Widget

<div align="center">
<img src="assets/09-widget.png" width="380" alt="Widgets auf dem Home-Bildschirm, klein und mittel">
<img src="assets/10-sperrbildschirm.png" width="190" alt="Widgets auf dem Sperrbildschirm">
</div>

Gibt es für den Home- und den Sperrbildschirm. Auch hier gilt die Regel von oben: Ist der Stand älter als eine Stunde, wird das Widget von selbst grau, auch wenn die App zu ist.

*Alle Bilder sind aus dem Simulator und zeigen simulierte Werte.*

## Wie alles zusammenhängt

```mermaid
flowchart LR
    App["App<br/>iPhone / Mac"] <-->|"WLAN<br/>REST + WebSocket"| ESP["ESP32<br/>Zeitpläne, Regelung, Grenzen"]
    Sens["Sensoren<br/>Nährstoffe, Temperatur,<br/>Licht, Füllstand"] --> ESP
    ESP --> P1["Tauchpumpe<br/>Umwälzung"]
    ESP --> P2["Dosierpumpe<br/>Dünger"]
```

Die App findet das Gerät per Bonjour, gekoppelt wird mit einer PIN. Danach liegt der Zugang im Schlüsselbund. Was App und ESP32 miteinander reden, steht komplett in [docs/API.md](docs/API.md). So konnte ich die App bauen, ohne dass es das Gerät schon gibt.

So sieht ein Stück einer Antwort aus (gekürzt):

```json
{
  "measurements": { "water_temp_C": 21.0, "ec_mS_cm": 1.62, "ph": null, "level_pct": 78 },
  "sensor_status": { "ec_mS_cm": "ok", "ph": "not_installed" }
}
```

Fehlt ein Sensor, steht da `null` und `not_installed`. Die App blendet ihn dann aus und denkt sich nichts aus.

### Elektronik

| Teil | Anschluss am ESP32 |
|---|---|
| Tauchpumpe über MOSFET | GPIO25 |
| Dosierpumpe über MOSFET | GPIO26 |
| Luft (BME280) und Licht (BH1750) | I²C, GPIO21 und GPIO22 |
| Wassertemperatur (DS18B20) | GPIO4 |
| Nährstoffe (TDS-Sensor) | Signal GPIO35, Versorgung GPIO27 |
| Schwimmerschalter im Tank | GPIO34 |

Versorgt wird alles von einem 5-V-Netzteil mit Sicherungen. Den Schaltplan kann man mit [draw.io](https://app.diagrams.net) öffnen: [Elektrik-Architektur.drawio](hardware/Elektrik-Architektur.drawio).

### Wenn etwas schiefgeht

So ist es festgelegt, in der Firmware muss ich es noch fertig bauen:

- Ist der Tank leer, bleibt die Pumpe aus, egal was die App sagt.
- Fällt das WLAN aus, läuft der Zeitplan weiter.
- Kennt das Gerät die Uhrzeit nicht, läuft ein Notprogramm: 15 Minuten an, 75 Minuten aus.
- Ohne Uhrzeit oder nach 10 Minuten ohne WLAN wird nicht automatisch gedüngt.
- Pro Dosis, Stunde und Tag gibt es feste Obergrenzen.

Getestet wird erst ohne Wasser, dann mit Wasser und ganz am Ende mit Dünger.

## Selbst ausprobieren

Du brauchst nur einen Mac mit aktuellem Xcode, keine Hardware. Die App startet mit einem simulierten Gerät.

```bash
git clone https://github.com/ghostak108/Herbs.git
cd Herbs/Frontend/HydroApp
open HydroApp.xcodeproj
```

Dann im Simulator starten, ab iOS 26 oder macOS 26. Für ein echtes iPhone musst du in Xcode dein eigenes Team und eigene Bundle-IDs eintragen, auch für die App Group vom Widget.

Die Tests laufen ohne Simulator:

```bash
cd Herbs/Frontend/Tests
./run-widget-tests.sh
./run-autodosing-tests.sh
```

Davon gibt es 21 Skripte, dazu 10 Oberflächentests in Xcode. Mit `./run-fake-device.sh` startet ein Fake-Gerät im WLAN. Damit teste ich die App auf dem iPhone, auch mit gestörter Verbindung.

## Was wo liegt

```text
Frontend/HydroApp/   die App mit Widget (Xcode-Projekt)
Frontend/Tests/      Testskripte und Fake-Gerät
Frontend/Fixtures/   Beispielantworten vom Gerät
hardware/            Schaltplan und Stückliste
docs/                Schnittstelle, Hardware, Firmware
FeatureScript/       alte CAD-Entwürfe aus Onshape
```

Der Firmware-Code ist noch nicht hier drin.

## Wie es weitergeht

1. App auf dem iPhone durchtesten
2. Fehlende Teile bestellen, löten und messen
3. Sensoren und WLAN auf dem ESP32 zum Laufen bringen
4. App und Gerät das erste Mal verbinden
5. Eine Woche nur mit Wasser laufen lassen
6. Kräuter rein

Genauer steht es in der [ROADMAP.md](ROADMAP.md).

## Über mich

Ich bin Noah und studiere Mikrosystemtechnik. Bei Herbs kommt vieles davon zusammen: Elektronik, Mechanik und Software. Hier sieht man den echten Stand, auch das, was noch nicht klappt.

## Lizenz

Du kannst dir alles anschauen, die Rechte bleiben aber bei mir, siehe [LICENSE](LICENSE). Wenn du etwas davon verwenden willst, frag mich einfach vorher.
