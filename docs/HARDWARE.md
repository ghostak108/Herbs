# HARDWARE – Elektrik, Pins, Sicherheit, Teile

Quelle für Firmware, CAD und Einkauf. Teile und Status: `Stueckliste.csv` · Maße: `CAD-BAUTEILE.md` · Vertrag: `API.md` · Bild: `Elektrik-Architektur.drawio` (V5, **nur Übersicht und teilweise überholt, nicht danach verdrahten**).

Stand: 2026-12-22 (Gesamtprüfung). **Noch nichts aufgebaut, nichts gemessen.** Kennzeichnung: **[DB]** Datenblatt · **[H]** Händler/Hersteller-Seite · **[R]** gerechnet · **[V]** Vorschlag. Belege mit Links: `Archiv/Pruefung-2026-12-22/06-elektronik.md`.

## 1. Systembild

5-V-Netzteil → Sicherung → 5-V-Schiene → ESP32 und zwei MOSFETs (schalten die Masseseite) → Tauchpumpe und später Dosierpumpe. Sensoren an 3,3 V. Die App spricht per WLAN mit dem ESP32. Alles sitzt in der Elektronikbox neben dem Turm, nur Pumpe und Sonden sind im Tank.

## 2. Versorgung

| Teil | Festlegung |
|---|---|
| Netzteil | 5 V, **mindestens 3 A, Hohlstecker** (Entscheidung 46), CE, Schutzklasse II, steht außerhalb des Spritzbereichs. Ohne Dosierpumpe reichen 2 A (Spitze ca. 1,7 A), mit Dosierpumpe ca. 2,4 A bei versetztem Start [R] |
| Sicherung | Aufnehmen (Entscheidung 5). Vorschlag: RUEF135 am Eingang, je Pumpe RXEF075 [DB]. Eine Polyfuse löst erst beim doppelten Haltestrom aus, deshalb Netzteil und Sicherung **zusammen** wählen |
| Elko | 470 µF, mindestens 16 V, nahe am ESP32. Er überbrückt nur ca. 0,6 ms [R], den Pumpenanlauf muss das Netzteil liefern. Kabel kurz und mindestens AWG 22 |
| Pumpenstart | Pumpen nie gleichzeitig einschalten, 500 ms Versatz in der Firmware [V] |
| Brücke J1 | steckbar zwischen 5-V-Schiene und Board-Pin „V5“. **Zum Flashen J1 ziehen**, sonst speist der Mac die ganze Schiene samt Pumpen |
| Masse | Sternpunkt am Netzteileingang, Pumpenstrom nicht über den GND-Pin des ESP32 oder die Sensormasse |
| Spannung an „V5“ | nur 5 V. Unter 4,6 V sind die 3,3 V nicht mehr sicher [DB] |

## 3. Pinbelegung und Verdrahtung

Board: BerryBase NMCU-ESP32-U, WROOM-32 mit Platinenantenne, **38 Pins**, CP2102, Micro-USB, Reihenabstand 25,4 mm [H, am Produktfoto]. Aufdruck: Reset heißt **RST**, 5 V heißt **V5**. Alle Pins gegen das Datenblatt geprüft [DB], am eigenen Board noch nicht.

| Pin | Bauteil | Widerstand / Zusatz | ab |
|---|---|---|---|
| 3V3, GND | BME280, TDS, DS18B20, Pull-ups | Sensormasse getrennt zum Sternpunkt | C12 |
| GPIO21 SDA / GPIO22 SCL | BME280 (0x76/0x77), BH1750 (0x23), evtl. DS3231 (0x68) | Pull-ups meist auf dem Modul, sonst 4,7 kΩ | C12 |
| GPIO4 | DS18B20 | 4,7 kΩ nach 3V3 | C12 |
| GPIO34 | Schwimmer (ADC1, nur Eingang, kein interner Pull) | 10 kΩ nach 3V3, Schalter nach GND, Endwiderstände siehe Abschnitt 4 | C12 |
| GPIO35 | TDS-Signal (Grove gelb; rot = 3V3, schwarz = GND) | keiner | C12 |
| GPIO27 | reserviert: schaltbare Versorgung des TDS-Sensors | – | offen (43) |
| GPIO25 | MOSFET 1, Tauchpumpe | Gate-Pulldown 10 kΩ **Pflicht**, beim Booten ist der Pin hochohmig | C17 |
| GPIO26 | MOSFET 2, Dosierpumpe | Gate-Pulldown 10 kΩ, auch ohne Pumpe | C17, Pumpe C23 |
| GPIO5 / 18 / 19 / 23 | microSD ADA254: CS / CLK / DO / DI | Modul an die 5-V-Schiene, Signale bleiben 3,3 V | C19 |
| GPIO32 | pH-Modul, reserviert | Ausgang auf höchstens 2,45 V teilen | später |
| **CMD, CLK, SD0-SD3** | **nichts anschließen** | gehört zum Flash-Speicher, nicht zur SD-Karte | immer |
| GPIO0, 2, 12, 15 | nichts anschließen | bestimmen den Startmodus | immer |

GPIO13 und GPIO14 sind frei (Ultraschallsensor verworfen), aber nicht für Pumpen geeignet.

**MOSFET bei 3,3 V [DB]:** IRF520 nicht verwenden. Geeignet: Modul Adafruit 5648 (Pulldown und Freilaufdiode schon eingebaut, **nicht doppelt bestücken**) oder bedrahtet IRF3708 bzw. IRLB4132. IRLZ44N ist bei 3,3 V nicht spezifiziert. Einzel-MOSFET: GPIO → 220 Ω → Gate, 10 kΩ Gate nach GND, Source an GND, Drain an Pumpe Minus, Pumpe Plus an 5 V.
**Freilaufdiode:** 1N4001 vorhanden, reicht. Kathode (Ring) an +5 V.

## 4. Sicherheit (Checkliste für Aufbau und Firmware)

- [ ] **Schwimmer so einbauen, dass der Kontakt bei „Wasser da“ geschlossen ist.** Nur dann heißt ein Kabelbruch „leer“. Das entscheidet die Einbaulage, nicht die Firmware. Messung: `ARBEITSPLAN.md` N17.
- [ ] **Endwiderstände am Schwimmer** (entschieden, 42; Werte sind Vorschlag): am Schalter 10 kΩ parallel, 4,7 kΩ in Reihe. Dann gilt an GPIO34: 0 V Kurzschluss, ca. 1,06 V Wasser, ca. 1,96 V leer, 3,3 V Kabelbruch [R]. Alles außerhalb der Fenster zählt als leer und wird als `sensor_error:level_pct` gemeldet, nicht als „Tank leer“.
- [ ] Pumpenstrom nie über den Schwimmer führen. Schwimmer monatlich von Hand prüfen, ein klemmender Schwimmer bleibt unerkannt.
- [ ] **Trockenlaufschutz hat Vorrang vor allem**, auch vor „Hand an“ und Sicherheitsmodus. Vollständige Rangfolge: `API.md` Abschnitt 6. Nach „leer“ Sperrzeit (Wert offen, Wassertest), weil Rücklauf aus dem Turm den Stand um 3-7 mm hebt [R].
- [ ] **Vor Arbeiten an Schlauch, Pumpe oder Tank: Netzstecker ziehen.** Die Pause in der App reicht nicht, sie endet von selbst und die Pumpe läuft ohne Rückfrage an (Entscheidung 38).
- [ ] **EC nahe 0 ist ein Sensorfehler, kein niedriger Wert.** Eine abgezogene oder trockene Sonde liefert 0 V, die Regelung würde sonst düngen.
- [ ] **EC ab ca. 2,0 mS/cm ist „über Messbereich“** (Status `out_of_range`). Der Sensor endet rechnerisch bei 2,24 mS/cm und bleibt dort stehen.
- [ ] TDS nur messen, wenn die Pumpe steht und das Wasser ruhig ist. pH- und TDS-Sonde nie gleichzeitig versorgen.
- [ ] Harte Dosiergrenzen in der Firmware, zusätzlich eine **Laufzeitgrenze** je Dosis und je Tag, unabhängig von `steps_per_ml` (Entscheidung 40). Platzhalter 15 s und 60 ml gelten nur für Wasser.
- [ ] Netzteil nicht neben das Wasser, Kabel mit Tropfschleife (mindestens 30 mm) und nur von unten in die Box, jede Leitung steckbar und beschriftet.
- [ ] Reihenfolge: ohne Wasser → mit Wasser → erst zuletzt mit Dünger.
- [ ] Gegenprobe Isolation: EC mit an- und abgestecktem Pumpenkabel vergleichen. An der ausgeschalteten Pumpe liegen dauerhaft 5 V.

## 5. Dosierung nach Laufzeit

Menge = Förderrate × Laufzeit. **1 Schritt = 10 ms** (Entscheidung 1). Anlauf, Schlauchverschleiß und Spannung verfälschen kurze Läufe am stärksten, deshalb entscheidet Test T4 über die Mindestdosis.

**Dosiergrenzen (Entscheidung 40, Werte vor dem ersten Dünger berechnen):** höchste Einzeldosis = erlaubter EC-Sprung × kleinstes Volumen ÷ k, mit k = EC-Anstieg durch 1 ml Dünger in 1 l (selbst messen). Bei 1 l bedeuten 5 ml je nach Dünger schon +1,1 bis +6 mS/cm [R], das Ziel liegt bei 1,2-1,4.

## 6. Sensoren

| Messgröße | Teil | Grenze |
|---|---|---|
| EC | Seeed Grove TDS | 0-1000 ppm = ca. 0-2,0 mS/cm. EC in mS/cm = (133,42·U³ − 255,86·U² + 857,39·U) / 1000, U in Volt [H]. `analogReadMilliVolts()` nutzen, Temperatur kompensieren, mit 1,413 mS/cm prüfen |
| Wassertemperatur | DS18B20 (fehlt) | nötig für die EC-Kompensation |
| Luft | BME280 (fehlt, Ersatz offen) | Das vorhandene Modul ist laut Chip-ID (Register 0xD0 = 0x58, geprüft 2026-12-23) ein BMP280 ohne Feuchte; ein BME280 meldet 0x60. Einbauort außerhalb der Box |
| Licht | BH1750 (optional) | misst Helligkeit, keine Pflanzenleistung |
| Füllstand | Schwimmer WLSW1 | nur „OK“ oder „leer“ |
| pH | Modell und Bestellstand offen (Entscheidung 35) | bis zum Einbau `null`, Handmessung |

## 7. Mechanik

CAD nur in 3D Builds. Lastenheft `CAD-V2.md`, Schnittstellenmaße `CAD-BAUTEILE.md`. Heutiger Tank: innen Ø 133 × 49,7 mm, höchstens 690 ml. Alles außer Schläuchen und Elektrik wird selbst gedruckt. **Steigleitung ist der Schlauch, der der Pumpe beiliegt** (außen 8 mm); der Elecrow-Schlauch (4/6 mm) passt nur für die Dosierung.

## 8. Prüfstatus

| Was | Status |
|---|---|
| Pins, MOSFET, Pegel, Boot-Verhalten | gegen Datenblätter geprüft 2026-12-22, am Board offen |
| Strombudget, Sicherung | gerechnet, Anlaufstrom der Pumpe unbekannt (messen) |
| Schwimmer-Kontakt, Kabellängen, Sondenmaße | offen, Messblatt `CAD-V2.md` |
| Diagramm V5 | überholt (alter Tank, keine Masse, keine Sicherung), V6 ist Punkt C32 |

## 9. Teile und Bestand

Vollständig in `Stueckliste.csv`. **Da:** ESP32, Pumpe FIT0800 mit 1 m Schlauch, TDS-Sensor, Schwimmer WLSW1, 2 × 1N4001, Elecrow-Schlauch 5 m, microSD-Modul (geliefert 2026-12-21), BMP280-Modul (kein BME280, keine Feuchte) und Widerstände (zuhause, Werte ungeprüft). **Gedruckt:** Tank, Modul(e), Netztöpfe, 2 Deckel, Aufsatz, Wasserverteiler. Alles andere fehlt oder ist ungeklärt.
