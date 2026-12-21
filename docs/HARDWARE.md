# HARDWARE – Elektrik, Pins, Sicherheit und Mechanik (Stand V5, 5 V USB-C)

**Zweck:** Alles zur Hardware an einer Stelle in Textform, damit Firmware, CAD und Einkauf dieselben Annahmen nutzen. Das Bild steht in `Elektrik-Architektur.drawio` (V5), Teile und Preise in `Stueckliste.csv`, der Datenvertrag in `API.md`. Bei Widerspruch gilt die **neuere** Datei; Widerspruch bitte in `ABSTIMMUNG.md` melden.

Stand: 2026-12-14 · Zuletzt bearbeitet: Claude (Zwischenstand, Datei neu angelegt aus Diagramm V5, Stückliste und `ABSTIMMUNG.md`)

> **Ehrlichkeit:** Nichts in dieser Datei ist gegen Datenblätter der **gekauften** Teile geprüft (es ist noch nichts gekauft). Pinbelegung, Modelle und Werte sind Vorschläge. Was als „ESP32-Eigenschaft“ bezeichnet ist, ist allgemein dokumentiertes Verhalten des ESP32-WROOM-32 und muss am gekauften Board bestätigt werden.

---

## 1. Systembild in einem Satz

USB-C-Netzteil 5 V → 5-V-Schiene (Elko) → ESP32 (VIN) und zwei Low-Side-MOSFETs → Tauchpumpe (Umwälzung) und DC-Peristaltik-Dosierpumpe; Sensoren an 3,3 V vom ESP32; App (iPhone/Mac) spricht per WLAN im Heimnetz mit dem ESP32 (`API.md`).

## 2. Versorgung

| Teil | Festlegung (Vorschlag) | Quelle |
|---|---|---|
| Netzteil | USB-C 5 V, 2-3 A, fertiges CE-Netzteil (z. B. altes Handyladegerät) | Stückliste Pos. 2 |
| USB-C-Breakout | nur bei C-auf-C-Netzteil: Modul mit 5,1 kΩ CC-Widerständen, sonst liefert das Netzteil keine 5 V | Pos. 3 |
| 5-V-Schiene | Lochraster/Klemmen, **gemeinsame Masse**, Elko 470 µF gegen Einbrüche beim Pumpenanlauf (ESP32-Brownout) | Pos. 16 |
| Sicherung | **nicht in Noahs Liste** (E3 optional). Empfehlung: Poly-Fuse oder Sicherung am 5-V-Eingang, Entscheidung 5 in `RESTPLAN.md` | E3 |
| Entfallen | 12-V-Netzteil, Buck 12→5 V, 12-V-Sicherung/Schalter, Wago-Verteilung (siehe `PROJEKT-HISTORIE.md`, Abschnitt „Verworfen“) | E1-E7 |

Offen: echter Strom der beiden Pumpen (Anlauf und Dauer) → reicht 2-3 A? Erst nach Kauf messbar (`RESTPLAN.md`, Hardware).

## 3. Pinbelegung (Vorschlag, Diagramm V5)

| Funktion | ESP32-Pin | Anschluss / Bauteil | Hinweis |
|---|---|---|---|
| I²C SDA / SCL | GPIO21 / GPIO22 | BME280 (0x76) oder AHT20 (0x38), BH1750 (0x23, optional), DS3231 (0x68, optional) | 3,3 V; kurze Leitungen |
| 1-Wire | GPIO4 | DS18B20 wasserdicht | Pull-up 4,7 kΩ nach 3,3 V |
| Füllstand Tank | GPIO34 | Schwimmerschalter (nur 0/100 %) | **GPIO34-39 sind beim ESP32 reine Eingänge ohne internen Pull-up/Pull-down: externer Widerstand 10 kΩ nötig** (neu ergänzt 2026-12-14) |
| TDS (analog) | GPIO35 | Analoger TDS-Sensor | Nur ADC1-Pins (GPIO32-39), ADC2 ist bei aktivem WLAN nicht nutzbar |
| pH (analog) | GPIO32 | Analoges pH-Modul (Pos. 20) | Vorschlag; ADC1; Spannungsteiler prüfen, falls das Modul 5 V ausgibt |
| Ultraschall Wasserstand | GPIO13 (Trig) / GPIO14 (Echo) | JSN-SR04T (Pos. 21, optional) | Vorschlag; Echo-Pegel auf 3,3 V teilen |
| Tauchpumpe | GPIO25 | MOSFET 1 (Gate) | Gate-Pulldown 10 kΩ |
| Dosierpumpe | GPIO26 | MOSFET 2 (Gate) | Gate-Pulldown 10 kΩ |
| microSD (SPI) | GPIO5 / 18 / 19 / 23 | microSD-Modul 3,3 V | **nur falls Entscheidung 3 = mit SD** |

Vor dem Löten: Pins gegen das Pinout der **gekauften** Platine prüfen (DevKits unterscheiden sich in Beschriftung und Pinzahl).

## 4. Sicherheit und Schaltungsdetails (Checkliste für Aufbau und Firmware)

Gesammelt aus `ABSTIMMUNG.md` (Eintrag Budget-Liste) und der Durchsicht am 2026-12-14. Alles Vorschlag, nicht geprüft.

- [ ] **Gate-Pulldown 10 kΩ** an beiden MOSFETs: Pumpe bleibt aus, solange der ESP32 bootet (viele Module haben ihn schon, dann nicht doppelt).
- [ ] **Freilaufdiode** (Stückliste: z. B. 1N5819) parallel zu jeder Pumpe, Kathode an +5 V.
- [ ] **Logic-Level-MOSFET**: muss bei 3,3 V Gate-Spannung voll durchschalten (IRLZ44N oder Modul, laut Datenblatt prüfen).
- [ ] **Elko 470 µF** an der 5-V-Schiene, nahe am ESP32.
- [ ] **Pull-up 10 kΩ an GPIO34** (Schwimmer), Schaltlogik in der Firmware festlegen (offen = niedrig oder hoch).
- [ ] **TDS nur gepulst messen** und **nie, während eine Pumpe läuft** (Störungen auf der Masse, Korrosion der Sonde).
- [ ] **Firmware-Failsafe** laut `API.md` Abschnitt 6: WLAN/Zeit weg → Tauchpumpe AN, Dosierung AUS, Stundengrenze gilt. **Trockenlaufschutz** (Schwimmer) hat Vorrang vor „Pumpe AN“.
- [ ] **Harte Dosiergrenzen in der Firmware** (`hard_limits`), nicht nur in der App.
- [ ] **Spritzwasserschutz:** Elektronik oberhalb der Wasserlinie, Kabel mit **Tropfschleife** ins Gehäuse, Durchführungen unten oder seitlich, keine offenen Schlitze nach oben (der aktuelle Deckel hat 5 Lüftungsschlitze, je nach Einbaulage prüfen). Netzteil nicht in den Feuchtbereich.
- [ ] **Beschriftung:** Kabel und Stecker beschriften (Pumpe 1/2, Sensoren), Pinbelegung als Zettel ins Gehäuse.
- [ ] **Erster Test mit Wasser statt Dünger** (Testplan in `RESTPLAN.md`, Abschnitt T).

## 5. Dosierung nach Laufzeit (Modell)

Die DC-Peristaltikpumpe hat keinen Schrittzähler. Modell: gefördertes Volumen = Förderrate × Laufzeit, mit Förderrate in ml/s aus der Kalibrierung. Die Förderrate ist nicht konstant: Anlauf und Nachlauf des Motors, Schlauchverschleiß und Spannungseinbruch verfälschen kurze Läufe am stärksten. Deshalb sind die Mindestdosis (Entscheidung 2) und die Dauer des Kalibrierlaufs (Entscheidung 1) offen.

Der App-Vertrag kennt `steps_per_ml` und `dosing_calibrate` mit `steps`. Wie ein „Schritt“ in Laufzeit übersetzt wird, entscheidet Noah (`RESTPLAN.md`, Entscheidung 1; Rechnung in `API.md` Abschnitt 6, Hinweis).

## 6. Sensoren: Grenzen der Budget-Teile

| Messgröße | Teil | Grenze / offen |
|---|---|---|
| EC (`ec_mS_cm`) | Analoger TDS-Sensor | Laut Händlerangaben bis ca. 1000 ppm (ca. 2 mS/cm), ca. ±10 %; Umrechnung TDS → EC und Temperaturkompensation in der Firmware; Kalibrierlösung (Stückliste Z1) nicht in Noahs Liste. Entscheidung 4 |
| Wassertemperatur | DS18B20 | nötig für die EC-Kompensation |
| Luft (Temperatur, Feuchte, **Luftdruck**) | BME280 (seit Entscheidung 18, 2026-12-21; AHT20 hat keinen Luftdruck) | Viele billige „BME280“ sind BMP280 ohne Feuchte: vor dem Einbau prüfen. Luftdruck braucht ein neues API-Feld (M1, nur mit Freigabe) |
| Licht | BH1750 (optional) | ohne Sensor bleibt `lux` auf `not_installed` |
| Füllstand Tank | Schwimmerschalter | nur „OK/Niedrig“; App-Standardanzeige ist noch „Prozent“ (Entscheidung 8) |
| pH | **bestellt (Noah, 2026-12-14), Modell offen**, soll dauerhaft im Wasser bleiben | Entscheidung 5 „weglassen“ ist damit überholt (`RESTPLAN.md` Entscheidung 15). Bis zum Einbau bleibt `ph` = `null` (der Mock kann pH seit API v1.2 liefern; die Werte dort sind Platzhalter). **Ungeprüft:** Dauerbetrieb im Wasser, Kalibrierung (Pufferlösungen), Störung mit dem EC-Sensor, Pin/ADC. Wird für die automatische Düngung als Sperrbedingung gebraucht (`APP-AUSBAU.md` Phase 13) |
| Dünger-Vorrat, Leckage | – | nicht verbaut (Entscheidung 5) |

## 7. Mechanik und CAD (Onshape)

- **Behälter** (aus STL-Auswertung 2026-12-13, vorläufig): außen Ø 160 mm, Höhe 100 mm, Öffnung oben **Ø 80 mm**, Wasserraum ca. 1,76 l brutto. Turm-Element Ø 85 mm. Die STL-Quellen liegen **nur in Noahs `~/Downloads`**, nicht im Projekt (`RESTPLAN.md`, CAD).
- **`FeatureScript/Pumpenhalterung.fs`**: Standard 50 × 35 × 40 mm (keine echte Pumpe vermessen), muss durch die Ø-80-Öffnung (Warnung > 78 mm Diagonale), beschweren oder ankleben (schwimmt sonst auf).
- **`FeatureScript/ESP32_Gehaeuse.fs`**: außen 73,9 × 34,7 × 20 mm, Innenraum ca. 70 × 31 mm **nur für das ESP32-Board**. Für Lochraster + 2 MOSFET-Module + TDS-Platine + USB-C-Zuleitung **zu klein**; Montage seitlich am Behälter (Sattel R 80 mm); Deckel mit 5 Lüftungsschlitzen.
- **Fehlt ganz:** Halterung für Dosierpumpe und Düngerbehälter, Schlauchführung, Halterung Schwimmerschalter und Sensoren im Tank.
- Die beiden `.fs`-Dateien sind **identisch mit den Feature Studios in MAIN** (`35b3f3aeebb4142c9ed86daa`, `21ed7b81673b0f2d0912e3ef`, Stand 2026-12-13). Deshalb wurden ihre Kopfkommentare beim Zwischenstand bewusst **nicht** geändert; sie enthalten keine Reste der 12-V-Welt. Im Part Studio von MAIN ist das Feature noch **nicht eingefügt** (kann nur Noah, das MCP schreibt nicht in Part Studios).

## 8. Prüfstatus

| Was | Status |
|---|---|
| Diagramm V5 | im draw.io-Viewer gerendert (letzter Chat); 3 kleine Textänderungen am 2026-12-14 (Pull-up GPIO34, Mac-Installation, Leitungsbeschriftung „Digital“) **nicht neu gerendert** |
| Pinbelegung, Bauteilmodelle, Netzteilgröße | nicht gegen Datenblätter geprüft |
| Preise | nur Noahs Angaben (Summe der Spannen nachgerechnet: 38-82 €) |
| Mechanik | Volumen der FeatureScript-Körper gegen Handrechnung geprüft (2026-12-13); keine echten Bauteilmaße, kein Testdruck |
| Elektrik real | nichts aufgebaut, nichts gemessen |
