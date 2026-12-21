# FIRMWARE-WORKFLOW – Regeln und Phasenplan für die ESP32-Firmware

Gilt für **Claude und Codex**, sobald an der Firmware gearbeitet wird. Muster: `APP-WORKFLOW.md` (gleiche Usage-Regeln, gleiches Übergabe-Protokoll „Jetzt neuer Chat“, gleiche Zusammenarbeit Abschnitt 6).

Stand: 2026-12-15 · Zuletzt bearbeitet: Claude (Audit: Fixtures-Zahl, Ordner nicht mehr geteilt) · **Status: noch nicht begonnen, `Firmware/` existiert noch nicht.**

---

## 1. Grundlagen

- **Vertrag:** `API.md` v1. Die Firmware richtet sich danach, nicht umgekehrt. Änderungen nur mit Eintrag in `ABSTIMMUNG.md`.
- **Referenzantworten:** `Frontend/Fixtures/` (38 JSON-Dateien). Jede Antwort der Firmware muss strukturell zu den Fixtures passen; die App liest sie mit denselben Modellen (Decode-Test).
- **Hardware:** `HARDWARE.md` (Pins, Sicherheit), `Elektrik-Architektur.drawio` (V5), `Stueckliste.csv`. Alles Vorschlag, bis die gekauften Teile geprüft sind (`RESTPLAN.md`, H5).
- **Offene Entscheidungen**, die die Firmware betreffen (`RESTPLAN.md`, Abschnitt 1): 1 (Schrittdauer der Dosierpumpe), 2 (Mindestdosis), 3 (microSD), 9 (Werkzeug), 10 (WLAN-Ersteinrichtung).
- **Status-Datei:** Solange es keine eigene `FIRMWARE-STATUS.md` gibt, wird der Firmware-Stand im Log von `ABSTIMMUNG.md` und hier in Abschnitt 3 (Phasenstatus) geführt. Ab Phase F1 lohnt sich eine eigene Status-Datei nach dem Muster von `APP-STATUS.md`.

## 2. Regeln (zusätzlich zu `APP-WORKFLOW.md` Abschnitt 2)

1. **Plan zuerst**, Noahs OK, dann bauen. Ein Phase = ein Chat.
2. **Keine Secrets im Git und im geteilten Ordner:** WLAN-Passwort, PIN-Startwert, Tokens gehören in eine nicht versionierte Datei (`Firmware/**/secrets*.h` steht in `.gitignore`). Der Projektordner liegt seit 2026-12-15 lokal und ist nicht mehr mit Freunden geteilt; Sicherungen (Time Machine, Git-Bundle) enthalten aber auch nicht versionierte Dateien. Vorschlag bleibt: `secrets.h` nur lokal oder als Vorlage `secrets.example.h` ohne echte Werte.
3. **Sicherheit vor Funktion:** Pumpen beim Boot aus, harte Dosiergrenzen (`hard_limits`) als Konstanten im Code, Trockenlaufschutz vor jeder Pumpe, Failsafe laut `API.md` Abschnitt 6. Jede Phase mit Aktoren testet zuerst **ohne Wasser**, dann **mit Wasser statt Dünger**.
4. **Flashen macht Noah** (USB am Mac) oder Claude per Kommandozeile nur nach Noahs OK für diesen Schritt. Kein OTA ohne eigene Entscheidung.
5. **Nur verifizierte Hardwarewerte:** Pins, I²C-Adressen und Kalibrierwerte erst nach Prüfung am gekauften Teil als „geprüft“ markieren.

## 3. Phasenplan mit Start-Prompts

Legende: ⬜ offen · 🔄 läuft · ✅ fertig

### Phase F0 – Setup ⬜
Werkzeug entscheiden (Entscheidung 9, Empfehlung PlatformIO + Arduino-ESP32), Ordner `Firmware/` mit Projektgerüst, Board-Typ, serielle Ausgabe, Build per Kommandozeile, `secrets.example.h`. Voraussetzung: ein ESP32-Board (auch ohne restliche Teile).

```
Lies PROJEKT-UEBERSICHT.md, FIRMWARE-WORKFLOW.md, HARDWARE.md, RESTPLAN.md (Entscheidungen 9 und 10) und die obersten Einträge von ABSTIMMUNG.md. Phase F0: Lege das Firmware-Projekt in Firmware/ an (Werkzeug laut Entscheidung 9), baue ein Minimalprogramm mit serieller Ausgabe und prüfe den Build per Kommandozeile. Keine Secrets ins Git. Erst Plan, dann bauen.
```

### Phase F1 – Sensoren lesen ⬜
DS18B20, BME280/AHT20, BH1750 (optional), Schwimmer (GPIO34 mit externem Pull-up), TDS roh (gepulst, ADC1). Ausgabe seriell im Format von `measurements` und `sensor_status` (`API.md` Abschnitt 4), inklusive `missing`/`error`/`not_installed`.

```
Lies FIRMWARE-WORKFLOW.md, HARDWARE.md und API.md Abschnitt 1 und 4. Phase F1: Lies alle Sensoren aus und gib measurements und sensor_status seriell als JSON aus (Struktur wie Frontend/Fixtures/rest/state.json). Fehlende Sensoren als missing/not_installed. Erst Plan, dann bauen.
```

### Phase F2 – Aktoren und Sicherheit ⬜
MOSFET 1/2, Pumpen beim Boot aus, Dosierung nach Laufzeit (Entscheidung 1), alle Prüfungen aus `API.md` Abschnitt 6 in der dort genannten Reihenfolge, Stundenmenge, Mindestabstand, Trockenlaufschutz, Failsafe. Test ohne Wasser, dann mit Wasser (`RESTPLAN.md` T1, T3).

```
Lies FIRMWARE-WORKFLOW.md, HARDWARE.md Abschnitt 4-5 und API.md Abschnitt 6 und 8. Phase F2: Schalte Tauch- und Dosierpumpe über die MOSFETs mit allen Sicherheitsprüfungen der Firmware (Reihenfolge aus API.md Abschnitt 6, hard_limits als Konstanten, Trockenlaufschutz, Failsafe). Dosierung nach Laufzeit laut Entscheidung 1 in RESTPLAN.md. Noch kein Netzwerk. Erst Plan, dann bauen; Testablauf ohne Wasser beschreiben.
```

### Phase F3 – Netzwerk und Kopplung ⬜
WLAN (Entscheidung 10), NTP mit Zeitzone, mDNS `hydro.local` mit Dienst `_http._tcp`, `GET /api/v1/info`, `POST/DELETE /api/v1/pair` (PIN, Sperre nach 5 Fehlversuchen, Tokens im NVS), Bearer-Prüfung, `GET /api/v1/state`.

```
Lies FIRMWARE-WORKFLOW.md und API.md Abschnitt 1-4. Phase F3: WLAN, NTP, mDNS (hydro.local, _http._tcp), GET /info, Kopplung per PIN mit Token (POST/DELETE /pair, 429 nach 5 Fehlversuchen), Bearer-Prüfung und GET /state. Antworten mit Frontend/Fixtures vergleichen. Erst Plan, dann bauen.
```

### Phase F4 – Steuerung und Einstellungen ⬜
`POST /api/v1/control` (idempotent über `request_id`, letzte 16 merken), `GET/PUT /api/v1/settings` (Merge Patch, `settings_rev`, `409 rev_conflict` mit `settings`, `422`), Zeitpläne im Gerät (lokale Zeit, über Mitternacht), Fehlerformat Abschnitt 9.

```
Lies FIRMWARE-WORKFLOW.md und API.md Abschnitt 6, 8 und 9. Phase F4: POST /control (idempotent), GET/PUT /settings (Merge Patch, settings_rev, rev_conflict mit settings, validation_failed), Zeitpläne für Tauchpumpe und Dosierung im Gerät, **inkl. optionalem `cycle {on_s, off_s}` der Tauchpumpe (API v1.1, `API.md` Abschnitt 8; Referenzlogik: `Frontend/HydroApp/HydroApp/Models/CirculationPlan.swift`, Tests in `Frontend/Tests/CareTests`; Zyklen laufen im Gerät auch ohne App, Grenzen/`hard_limits` für Zyklen noch offen)**. Fehlerbodies wie Frontend/Fixtures/errors. Erst Plan, dann bauen.
```

### Phase F5 – WebSocket ⬜
`/ws` mit Bearer beim Upgrade, `hello`, `state` alle 2 s, `event` sofort, `ping`/`pong`, `seq`, höchstens 2 Verbindungen (`503 busy`).

```
Lies FIRMWARE-WORKFLOW.md und API.md Abschnitt 7. Phase F5: WebSocket /ws laut Vertrag (hello, state, event, ping/pong, seq, max. 2 Clients). Prüfe mit der App (Einstellungen → Echtes Gerät) und vergleiche mit Frontend/Fixtures/ws. Erst Plan, dann bauen.
```

### Phase F6 – Verlauf und Ereignisse ⬜
Je nach Entscheidung 3: Aufzeichnung auf microSD (oder Flash), `GET /api/v1/history` mit Buckets (`res`, `res_s`, 1000-Punkte-Grenze, `null`-Lücken, Chunked Transfer), `GET /api/v1/events`.

```
Lies FIRMWARE-WORKFLOW.md, API.md Abschnitt 5 und RESTPLAN.md Entscheidung 3. Phase F6: Aufzeichnung (SD oder Flash laut Entscheidung), GET /history mit res/res_s-Logik und null-Lücken, GET /events. Erst Plan, dann bauen.
```

### Phase F7 – Integration mit der App ⬜
Checkliste `APP-GERAETETEST.md` Abschnitt 3 „Mit echtem ESP32“ und `RESTPLAN.md` T4-T8.

```
Lies FIRMWARE-WORKFLOW.md, APP-GERAETETEST.md Abschnitt 3 und RESTPLAN.md Abschnitt T. Phase F7: Gemeinsamer Test App ↔ ESP32 Schritt für Schritt mit Noah (ein Schritt pro Nachricht), erst Wasser statt Dünger. Befunde in ABSTIMMUNG.md und APP-STATUS.md.
```

### Phase F8 – Robustheit ⬜
Watchdog, Brownout-Verhalten, Neustart-Verhalten (Pumpe `auto`, Failsafe), Speicherverbrauch (2 WebSockets, 8 Tokens), Dauertest (`RESTPLAN.md` T9). OTA und BLE-Provisioning erst nach eigener Entscheidung.

```
Lies FIRMWARE-WORKFLOW.md, HARDWARE.md und RESTPLAN.md Abschnitt T. Phase F8: Robustheit (Watchdog, Brownout, Neustart, Speicher bei 2 WebSockets), Dauertest vorbereiten. Erst Plan, dann bauen.
```

## 4. Übergabe

Wie `APP-WORKFLOW.md` Abschnitt 3: Eintrag oben in `ABSTIMMUNG.md`, Phasenstatus hier auf ✅, Commit vorschlagen (nur nach Noahs Ja; pushen nur auf seine ausdrückliche Anweisung), dann fertigen Prompt für die nächste Phase an Noah.

## Hinweis aus dem App-Plan (2026-12-14, noch nicht beschlossen)

`APP-AUSBAU.md` (Phasen 12-14) plant additive API-Erweiterungen, die die Firmware später mitbauen muss, sobald Noah sie freigibt: **Pumpen-Zyklen** (`cycle` an/aus in der Zeitplanzeile), **vollautomatische Düngung** (Regelung im Gerät mit Mischzeit, Stunden-/Tagesgrenzen, Sperren bei Sensorfehler/Alarm/Tank leer/Pumpe aus/pH außerhalb des Bereichs; Einstellungen `auto_dosing`, Zustand `auto_dosing`, Ereignisse), **pH-Sensor** (bestellt, dauerhaft im Wasser, Modell offen) und **Werkskalibrierung** (`dosing.calibration_source`, `fertilizer_name`, `factory_steps_per_ml`; **seit 2026-12-20 `API.md` v1.3 festgelegt**, Regeln in Abschnitt 8: `PUT` mit neuem `steps_per_ml` setzt `user`, der Werkswert setzt `factory`, `calibration_source`/`factory_steps_per_ml` nur lesbar; **1 Schritt = 10 ms Laufzeit**, Entscheidung 1; für F2/F5 relevant). Details und Entscheidungen: `RESTPLAN.md` 14-17. **Seit 2026-12-14 (`API.md` v1.2, Schritt 13a) ist der Vertrag für die Auto-Düngung festgelegt** (Einstellungen `auto_dosing`/`ph_guard`, Zustand `auto_dosing`, Ereignisse `auto_dose_started`/`auto_dose_finished`/`auto_dosing_blocked`, Sperrgründe). **Referenzlogik:** `Frontend/HydroApp/HydroApp/Models/AutoDosingPlan.swift` (Prüfreihenfolge: Sensor, veraltet, Plausibilität, pH, kritischer Alarm, Tank, Pumpe, Kalibrierung; dann laufende Dosis, Mischzeit, Abweichung; danach Stunden-/Tagesgrenzen und `hard_limits`), Tests `Frontend/Tests/run-autodosing-tests.sh`. Die Parameterwerte sind offen; ohne vollständige Parameter bleibt der Zustand `off`. Zu bauen in der Firmware: Speicherung der Parameter (NVS), Zähler (Dosen je Stunde, ml je Tag) auch nach Neustart, `stale`-Erkennung (Alter des Messwerts), Plausibilitätsprüfung der Sensoren, Ereignisse nur beim Wechsel.
