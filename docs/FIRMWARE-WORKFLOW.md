# FIRMWARE-WORKFLOW – Regeln, Technik und Stand der ESP32-Firmware

Plan und Start-Prompts: `ARBEITSPLAN.md` C10 bis C26 · Bauen und Flashen: `Firmware/README.md` · Vertrag: `API.md` · Pins: `HARDWARE.md`. Die früheren Phasen F0 bis F8 sind durch die C-Punkte ersetzt.

Stand: 2026-12-22

## 1. Regeln (zusätzlich zu `AGENTS.md`)
1. `API.md` gibt vor, die Firmware folgt. Antworten müssen zu `Frontend/Fixtures/` passen (dieselben Dateien liest die App im Decode-Test).
2. **Sicherheit vor Funktion:** Pumpen beim Boot aus, `hard_limits` als Konstanten, Trockenlaufschutz vor jeder Pumpe, Failsafe nach `API.md` Abschnitt 6. Rangfolge der Pumpe, Dosis-Konto und Zeitregeln stehen dort seit v1.5 verbindlich.
3. Aktoren zuerst ohne Wasser, dann mit Wasser, nie zuerst mit Dünger.
4. Pins, Adressen und Kalibrierwerte erst nach Prüfung am gekauften Teil als „geprüft“ eintragen (`HARDWARE.md`).
5. Logik ohne Arduino in `lib/HerbsCore`, mit nativem Test. Referenz: `CirculationPlan.swift`, `AutoDosingPlan.swift`.
6. Nur PlatformIO aus der VS-Code-Erweiterung (`~/.platformio/penv/bin/pio`), Versionen festgeschrieben, keine zweite Installation.
7. Kein OTA ohne eigene Entscheidung.
8. **Watchdog, Abschaltung bei Absturz und unabhängiger Abschalt-Timer gehören zum ersten Pumpenausgang**, nicht ans Ende. Ein Absturz setzt beim ESP32 die Pins nicht zurück, die Pumpe liefe weiter.
9. Eine Dosis wird mit voller Menge verbucht, **bevor** die Pumpe angeht. Nach einem Neustart wird nie fortgesetzt.
10. Ungültiger oder fehlender Sensorwert ist nie „in Ordnung“: EC nahe 0, Füllstand unklar und pH `missing` sperren.

## 2. Technik

| Thema | Festlegung |
|---|---|
| Werkzeug | `espressif32 @ 8.0.0`, Arduino-Core 3.3.12, Board `esp32dev` |
| Partition | seit C10 `min_spiffs.csv` (2 × 1,97 MB). Die Standardtabelle reicht nicht für Bluetooth-Einrichtung (139 %) |
| Speicher, gemessen | F0, C10, C11 und C22 269 KB Flash (13,7 % von 1.966 KB), 22 KB RAM (6,7 %); `HerbsCore` und ArduinoJson zählen noch nicht mit, weil `main.cpp` sie erst ab C12/C13 benutzt · WLAN, Server, WebSocket, JSON, NVS und SD zusammen 1.050 KB · mit OTA 1.076 KB · mit Bluetooth-Einrichtung 1.819 KB |
| Webserver | `esp_http_server` aus dem Core. 401 und 503 vor dem WebSocket-Handshake brauchen `-Wl,--wrap=httpd_ws_respond_server_handshake` (baut, am Gerät unerprobt). Rückfall: ESPAsyncWebServer |
| Bibliotheken | ArduinoJson 7.4.3, OneWire 2.3.8, DallasTemperature 4.1.0, Adafruit BMP280 3.0.0 (für das vorhandene Modul, Chip-ID `0x58`), Adafruit BME280 2.3.0 (nur für einen echten BME280, bricht bei anderer Chip-ID ab), BH1750 1.3.0. Weitere gepflegte Bibliotheken sind erlaubt (Entscheidung 64), Version festschreiben, Größe messen (Bau mit Core 3.3.12 bisher nur für ArduinoJson geprüft) |
| Zeitzone | der ESP32 kennt keine IANA-Namen: `Europe/Berlin` → `CET-1CEST,M3.5.0,M10.5.0/3`, unbekannte Namen → 422. Umsetzung `LocalTime.h`, gegen die Zeitzonen-Datenbank des Macs für 2026 bis 2037 geprüft, am Board noch nicht |
| Zeitpläne | `Schedule.h`, rechnet mit der Wanduhr wie die App. Nachtfenster bei der Zeitumstellung eine Stunde kürzer oder länger, der Zyklus kann dabei einmal springen. Eine Dosierzeile ist nur in ihrer eingestellten Minute fällig |
| Einstellungen | `Settings.h`: Patch in den aktuellen Stand mischen, alles prüfen, speichern, erst dann übernehmen. Scheitert ein Schritt, bleibt der alte Stand. Gespeichert wird dasselbe JSON wie in `GET /settings`; beim Laden gelten dieselben Prüfungen. **Folge:** Wer `kHardLimits` senkt oder ein neues Pflichtfeld einführt, macht gespeicherte Einstellungen ungültig, das Gerät startet dann mit Werkseinstellungen. Neue Felder deshalb immer optional lesen |
| Alarme | `Alarms.h`: zählt Messungen, nicht Sekunden. Nur für Anzeige und Meldungen, nie zum Freigeben einer Pumpe. Scheitert ein Sensor 3-mal, ersetzt der Sensorfehler den Grenzwert-Alarm |
| Zustand | `State.h`: Pflichtfelder sind nie `null`, ein `ok` ohne Zahl wird als `error` gemeldet. Beginnzeiten sind Betriebszeit und werden erst beim Senden umgerechnet, so stimmen sie nach dem Zeitabgleich von selbst |
| Dosierung | `Dosing.h`: Eingeschaltet wird nur an einer Stelle (`launch`), und zwar erst, wenn die volle Menge gespeichert ist. Scheitert das Speichern, bleibt die Pumpe aus. Gespeichert wird das Alter, nicht der Zeitpunkt: Nach einem Neustart gilt die Zeit seit dem letzten Speichern als nicht vergangen, Sperren dauern dann eher länger. Ein unlesbares Konto gilt als ausgeschöpft. Das Konto belegt im Test mit 100 Dosen, 8 Zeitplanzeilen und 16 langen Kennungen unter 4000 Byte (Grenze einer NVS-Zeichenkette) |
| Aufbau | `HerbsCore` ohne Arduino mit Schnittstellen für Uhr, Speicher, Pumpenausgang, Sensoren, Ereignisse (`Interfaces.h`). `PumpOut::on` verlangt eine Höchstdauer: Der Ausgang geht ohne Erneuerung von selbst aus. **Ein** Steuer-Task besitzt beide Pumpen (Takt 100 ms), Sensoren, Webserver, Live-Kanal und SD laufen getrennt |
| Verlauf | beim Schreiben verdichten (5 min, 1 h). 30 Tage Rohdaten zu lesen dauert rechnerisch über 40 s |

Begründungen und Messprotokoll: `Archiv/Pruefung-2026-12-22/05-firmware.md`. Checkliste der Endpunkte, Pflichtfelder und Speicherinhalte: `04-api.md` Teil 4 im selben Ordner.

## 3. Stand

| Punkt | Stand |
|---|---|
| F0 Gerüst | gebaut 2026-12-22 (`4bd1c9b`), 3 native Tests grün, **noch nicht geflasht** (N4) |
| C10 Fundament | fertig 2026-12-22, 39 native Tests grün, nur am Mac geprüft |
| C11 Einstellungen, Alarme, Zustand | fertig 2026-12-22, 75 native Tests grün, nur am Mac geprüft |
| C22 Dosierlogik | fertig 2026-12-22, 137 native Tests grün, nur am Mac geprüft |
| C12 bis C21, C23 ff. | offen |
