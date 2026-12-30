# HARDWARE – Elektrik, Pins, Sicherheit, Teile

Quelle für Firmware, CAD und Einkauf. Teile und Status: `Stueckliste.csv` · Maße: `CAD-BAUTEILE.md` · Vertrag: `API.md` · Bild: `Elektrik-Architektur.drawio` (V6 mit Schaltplan und Lochraster) · Löten und erstes Einschalten: `LOCHRASTER.md`.

Stand: 2026-12-29 (C32). **Noch nichts aufgebaut, nichts gemessen.** Kennzeichnung: **[DB]** Datenblatt · **[H]** Händler/Hersteller-Seite · **[R]** gerechnet · **[V]** Vorschlag. Belege mit Links: `Archiv/Pruefung-2026-12-22/06-elektronik.md`.

## 1. Systembild

5-V-Netzteil → Sicherung → 5-V-Schiene → ESP32 und zwei MOSFETs (schalten die Masseseite) → Tauchpumpe und später Dosierpumpe. Sensoren an 3,3 V. Die App spricht per WLAN mit dem ESP32. Alles sitzt im Technikfach der Leuchte neben dem Tank, nur Pumpe und Sonden sind im Tank.

## 2. Versorgung

| Teil | Festlegung |
|---|---|
| Netzteil | 5 V, **mindestens 3 A, Hohlstecker** (Entscheidung 46), CE, Schutzklasse II, steht außerhalb des Spritzbereichs. Ohne Dosierpumpe reichen 2 A (Spitze ca. 1,7 A), mit Dosierpumpe ca. 2,4 A bei versetztem Start [R]. Gewählt: GST25E05-P1J, 5 V 4 A. Das kleinere PCE12 (2,4 A) passt **nicht** zur Sicherung |
| Sicherung | F1 am Eingang **PFRA 135** (hält 1,35 A, löst bei 2,7 A aus), F2 und F3 je Pumpe **PFRA 075** (0,75 / 1,5 A) [H]. Gleiche Werte wie RUEF135 und RXEF075, die BerryBase nicht führt. Eine Polyfuse löst erst beim doppelten Haltestrom aus, deshalb muss das Netzteil mehr als 2,7 A liefern: 4 A reichen. Bei 40 °C hält F1 nur noch ca. 1,12 A (Wert des RUEF135 [DB]). Umwälz- und Dosierpumpe zusammen brauchen ca. 1,14 A [R], das ist nur für die kurze Dosis in Ordnung. Werte nach gemessenem Anlaufstrom bestätigen |
| Elko | 470 µF, mindestens 16 V, nahe am ESP32. Er überbrückt nur ca. 0,6 ms [R], den Pumpenanlauf muss das Netzteil liefern. Kabel kurz und mindestens AWG 22 |
| Pumpenstart | Pumpen nie gleichzeitig einschalten, 500 ms Versatz in der Firmware [V] |
| Brücke J1 | steckbar zwischen 5-V-Schiene und Board-Pin „V5“. **Zum Flashen J1 ziehen**, sonst speist der Mac die ganze Schiene samt Pumpen |
| Masse | Sternpunkt an Klemme K1.2, drei getrennte Leitungen: Last, ESP32, Sensoren. Pumpenstrom nie über den GND-Pin des ESP32 oder die Sensormasse |
| Spannung an „V5“ | nur 5 V. Unter 4,6 V sind die 3,3 V nicht mehr sicher [DB] |

## 3. Pinbelegung und Verdrahtung

Board: BerryBase NMCU-ESP32-U, WROOM-32 mit Platinenantenne, **38 Pins**, CP2102, Micro-USB, Reihenabstand 25,4 mm [H, am Produktfoto]. Aufdruck: Reset heißt **RST**, 5 V heißt **V5**. Alle Pins gegen das Datenblatt geprüft [DB], am eigenen Board noch nicht.

| Pin | Bauteil | Widerstand / Zusatz | ab |
|---|---|---|---|
| 3V3 | BME280, BH1750, DS18B20, Pull-ups (TDS nur zum Testen, Brücke J2) | – | C12 |
| GND | TDS, Schwimmer, DS18B20 | eigene Sensormasse zum Sternpunkt. BME280, BH1750 und microSD an den GND-Pins des ESP32. Auf dem Steckbrett ohne Pumpe reicht ein GND | C12 |
| GPIO21 SDA / GPIO22 SCL | BME280 (0x76/0x77), BH1750 (0x23), evtl. DS3231 (0x68) | Pull-ups meist auf dem Modul, sonst 4,7 kΩ | C12 |
| GPIO4 | DS18B20 | 4,7 kΩ nach 3V3 | C12 |
| GPIO34 | Schwimmer (ADC1, nur Eingang, kein interner Pull) | 10 kΩ nach 3V3, Schalter nach GND, Endwiderstände siehe Abschnitt 4 | C12 |
| GPIO35 | TDS-Signal (Grove gelb; rot = GPIO27, schwarz = GND) | 0,1 µF nach GND | C12 |
| GPIO27 | Versorgung des TDS-Sensors, schaltbar (Entscheidung 43) | direkt. Sensor braucht 3-6 mA [H], der Pin liefert 20 mA, auf höchster Treiberstufe 40 mA [DB]. Dabei fallen ca. 0,1 V ab (Standardstufe ca. 0,2 V) [R]. Rückfall: Brücke J2 auf 3V3 | C12 |
| GPIO25 | MOSFET 1, Tauchpumpe | Gate-Pulldown 10 kΩ **Pflicht**, beim Booten ist der Pin hochohmig | C17 |
| GPIO26 | MOSFET 2, Dosierpumpe | Gate-Pulldown 10 kΩ, auch ohne Pumpe | C17, Pumpe C23 |
| GPIO5 / 18 / 19 / 23 | microSD ADA254: CS / CLK / DO / DI | Modul an die 5-V-Schiene, Signale bleiben 3,3 V | C19 |
| GPIO32 | pH-Modul, reserviert | Ausgang auf höchstens 2,45 V teilen | später |
| **CMD, CLK, SD0-SD3** | **nichts anschließen** | gehört zum Flash-Speicher, nicht zur SD-Karte | immer |
| GPIO0, 2, 12, 15 | nichts anschließen | bestimmen den Startmodus | immer |

GPIO13 und GPIO14 sind frei (Ultraschallsensor verworfen), aber nicht für Pumpen geeignet.

**MOSFET bei 3,3 V [DB]:** IRF520 nicht verwenden. Geeignet: Modul Adafruit 5648 (Pulldown und Freilaufdiode schon eingebaut, **nicht doppelt bestücken**) oder bedrahtet IRF3708 bzw. IRLB4132. **Gewählt: IRLB4132.** Garantiert ist er erst ab 4,5 V, bei 3,0 V leitet er laut typischer Kennlinie über 10 A [DB]. Für 0,4 A reicht das auch bei ungünstiger Schwelle (2,35 V), messen in `LOCHRASTER.md` Abschnitt 5. IRLZ44N ist bei 3,3 V nicht spezifiziert. Einzel-MOSFET: GPIO → 220 Ω → Gate, 10 kΩ Gate nach GND, Source an GND, Drain an Pumpe Minus, Pumpe Plus an 5 V.
**Freilaufdiode:** 1N4001 vorhanden, reicht. Kathode (Ring) an +5 V.

## 4. Sicherheit (Checkliste für Aufbau und Firmware)

- [ ] **Schwimmer so einbauen, dass der Kontakt bei „Wasser da“ geschlossen ist.** Nur dann heißt ein Kabelbruch „leer“. Das entscheidet die Einbaulage, nicht die Firmware. Laut Schaltbild des Händlers ist es hängend im Lieferzustand **umgekehrt**: Clip abziehen, Schwimmkörper umdrehen, Clip wieder aufstecken (`CAD-BAUTEILE.md` M4). Falsch herum meldet ein leerer Tank „Wasser da“, und die Pumpe läuft trocken. Deshalb **vor dem ersten Wasser** mit Durchgangsprüfer oder in C12 am Board prüfen: oben zu, unten offen.
- [ ] **Endwiderstände am Schwimmer** (entschieden, 42; Werte sind Vorschlag): am Schalter 10 kΩ parallel, 4,7 kΩ in Reihe. Dann gilt an GPIO34: 0 V Kurzschluss, ca. 1,06 V Wasser, ca. 1,96 V leer, 3,3 V Kabelbruch [R]. Alles außerhalb der Fenster zählt als leer und wird als `sensor_error:level_pct` gemeldet, nicht als „Tank leer“.
- [ ] Pumpenstrom nie über den Schwimmer führen. Schwimmer monatlich von Hand prüfen, ein klemmender Schwimmer bleibt unerkannt.
- [ ] **Trockenlaufschutz hat Vorrang vor allem**, auch vor „Hand an“ und Sicherheitsmodus. Vollständige Rangfolge: `API.md` Abschnitt 6. Nach „leer“ Sperrzeit (Wert offen, Wassertest), weil der Rücklauf aus den Schalen den Stand um ca. 8 mm hebt [R].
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

CAD nur in 3D Builds. Anlage ist die Leuchte mit 5 Pflanzen, Tank 2,46 l nutzbar plus 0,96 l Rest [R]. Messblatt und Tests: `CAD-BAUTEILE.md`. Alles außer Schläuchen und Elektrik wird selbst gedruckt. **Steigleitung ist der Schlauch, der der Pumpe beiliegt** (außen 8 mm); der Elecrow-Schlauch (4/6 mm) passt nur für die Dosierung.

## 8. Prüfstatus

| Was | Status |
|---|---|
| Pins, MOSFET, Pegel, Boot-Verhalten | gegen Datenblätter geprüft 2026-12-22, am Board offen |
| Strombudget, Sicherung | gerechnet, Anlaufstrom der Pumpe unbekannt (messen) |
| Schwimmer-Kontakt, Kabellängen, Sondenmaße | aus Händlerangaben, Fotos und Schätzung (2026-12-29), nicht gemessen, Messblatt `CAD-BAUTEILE.md` |
| Diagramm V6 und Lochraster-Plan | gezeichnet, gegen eine gemeinsame Netzliste geprüft (C32), nicht aufgebaut. V5 liegt in `Archiv/2026-12-29/` |

## 9. Teile und Bestand

Vollständig in `Stueckliste.csv`. **Da:** ESP32, Pumpe FIT0800 mit 1 m Schlauch, TDS-Sensor, Schwimmer WLSW1, 2 × 1N4001, Elecrow-Schlauch 5 m, microSD-Modul (geliefert 2026-12-21), BMP280-Modul (kein BME280, keine Feuchte) und Widerstände (zuhause, Werte ungeprüft). **Gedruckt:** Tank, Modul(e), Netztöpfe, 2 Deckel, Aufsatz, Wasserverteiler. Alles andere fehlt oder ist ungeklärt.
