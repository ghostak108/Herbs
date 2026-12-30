# API – Datenvertrag zwischen HydroApp und ESP32

**Status: v1, von Noah freigegeben (2026-12-14); additive Erweiterungen v1.1 (`cycle`), v1.2 (`auto_dosing`, `ph_guard`), v1.3 (`dosing.calibration_source`, `fertilizer_name`, `factory_steps_per_ml`), v1.4 (`air_pressure_hpa`, `water_level_pct`, `climate`, `climate_control`) und v1.5 (Verhalten in Störfällen, Dosiergrenzen, Pause mit Ende), ebenfalls freigegeben.** Diese Datei ist der Vertrag für App **und** Firmware. Änderungen nur mit Eintrag in `ABSTIMMUNG.md` (Entscheidung + Begründung), siehe `APP-WORKFLOW.md` Abschnitt 6.

Grundlage der Sensor-/Aktor-Liste: `Elektrik-Architektur.drawio` (bei Erstellung V4; seit 2026-12-14 gilt **V5**, 5-V-Budget-Liste, Zusammenfassung in `HARDWARE.md`). Der Vertrag ist dadurch **nicht** geändert, nur die Hinweise zur Hardware. Alle Hardwaredetails sind Vorschläge, nicht gegen Datenblätter geprüft; offene Punkte stehen in Abschnitt 11.

Stand: 2026-12-22 · Zuletzt bearbeitet: Claude (v1.5: Entscheidungen 34, 36 bis 42, 48, 54 bis 56). Werte mit dem Zusatz **offen** legt erst eine Messung fest, die Firmware führt sie als benannte Konstante.

---

## 1. Grundlagen

| Thema | Festlegung |
|---|---|
| Basis-URL | `http://hydro.local` (mDNS/Bonjour, Dienst `_http._tcp`); Fallback: manuelle IP |
| REST-Präfix | `/api/v1` |
| WebSocket | `ws://hydro.local/ws` |
| Format | JSON, UTF-8, `Content-Type: application/json` |
| Zeitstempel | UTC, ISO 8601, Sekundenauflösung, Suffix `Z`: `2026-12-14T10:15:30Z`. Vor dem ersten Zeitabgleich: 1970-01-01 plus Betriebszeit, **nie `null`** (Zeitregeln: Abschnitt 6) |
| Einheiten | **im Feldnamen** (`air_temp_C`, `ec_mS_cm`, `volume_ml`, `duration_s` …), nie als Freitext. Zahlen sind JSON-Zahlen mit Dezimalpunkt, keine Strings |
| Fehlende Werte | `null` (Wert nicht verfügbar), Grund steht in `sensor_status` |
| Unbekannte Felder | Die App **ignoriert** unbekannte Felder (Codable-Standard). Neue Felder dürfen additiv ergänzt werden, ohne die Version zu erhöhen. Umbenennen/Entfernen/Bedeutung ändern = `/api/v2` |
| Transport | Lokales Netz, HTTP ohne TLS (Kosten/Zertifikate auf dem ESP32). App braucht dafür in `Info.plist` `NSAppTransportSecurity → NSAllowsLocalNetworking` sowie `NSLocalNetworkUsageDescription` und `NSBonjourServices` (Phase 7) |
| Gleichzeitige Clients | Vorschlag: max. 2 WebSocket-Verbindungen (RAM des ESP32); weitere werden mit `503 busy` abgelehnt |

### Namen der Messgrößen (gelten überall: State, Verlauf, Schwellwerte)

| Feldname | Einheit | Quelle (laut Diagramm) | Anmerkung |
|---|---|---|---|
| `air_temp_C` | °C | BME280 | |
| `air_humidity_pct` | % rel. Feuchte | BME280 | |
| `lux` | lx | BH1750 | |
| `water_temp_C` | °C | DS18B20 | |
| `ec_mS_cm` | mS/cm | Analoger TDS-Sensor (ADC1, 3,3 V), Stand Budget-Liste 2026-12-14 (vorher Atlas EZO-EC) | Firmware rechnet TDS/Spannung in mS/cm um und kompensiert mit `water_temp_C`; Messbereich des Sensors meist nur bis ca. 2 mS/cm; Skalierung offen (Abschnitt 11) |
| `ph` | – (einheitenlos) | Analoge pH-Sonde, **Modell und Bestellstand offen** (Entscheidung 35); Einbau steht aus | Ohne verbauten Sensor: `null`, Status `not_installed`. Mit Sensor: Wert, Sperrgrenzen über `ph_guard` (v1.2) |
| `level_pct` | % | Füllstand Tank, GPIO34 (Budget-Liste: Schwimmerschalter) | Schwimmerschalter liefert nur 0 oder 100, siehe Abschnitt 11. Bleibt der Trockenlaufschutz (`level_empty`, `dry_run_protection`) |
| `air_pressure_hpa` | hPa | BME280 | **Neu in v1.4 (additiv).** Nur Anzeige. Ohne Sensor `null`, Status `not_installed` |
| `water_level_pct` | % (0–100, stufenlos) | Ultraschall-Wasserstand (Stückliste Pos. 21, optional) | **Neu in v1.4 (additiv).** Ergänzt `level_pct`, ersetzt es nicht. Ohne Sensor `null`, Status `not_installed` |

`sensor_status` je Messgröße: `ok` · `stale` (Wert älter als 3 Messintervalle **dieser** Messgröße) · `error` (Sensor antwortet fehlerhaft) · `missing` (nicht gefunden/Verbindung weg) · `not_installed` · `out_of_range` (**neu in v1.5**: Messbereich überschritten, der wahre Wert liegt mindestens beim gemeldeten).

**EC-Messung (v1.5, Entscheidungen 39 und 48):**
- EC hat einen **eigenen Messtakt** und wird nur bei stehender Pumpe gemessen, bevorzugt in Pausen, die es ohnehin gibt. Takt und Beruhigungszeit: **offen**.
- Eine zusätzliche Messpause ist keine Sperre (`pump_off`) und erzeugt kein Ereignis `circulation_changed`.
- Nahe 0 mS/cm: Status `error`, Wert `null` (Sonde abgezogen oder trocken), nie „zu wenig Dünger“. Schwelle: **offen**.
- Ab ca. 2,0 mS/cm: Status `out_of_range`, der Wert bleibt stehen, `ec_mS_cm_high` bleibt aktiv.
- Kalibrierung von EC und pH vorerst nur über die serielle Konsole, kein Feld im Vertrag (Entscheidung 55).

**Füllstand (v1.5, Entscheidung 42):** Der Tank gilt als **leer**, wenn `level_pct` 0 ist **oder** der Status nicht `ok` ist. Ein Sensorfehler wird als `sensor_error:level_pct` gemeldet, nicht als `level_empty`. Freigabe erst, wenn der Schwimmer eine Mindestzeit durchgehend Wasser meldet. Mindestzeit: **offen** (Wassertest).

---

## 2. Authentifizierung (Entscheidung Noah, 2026-12-14)

Kopplung per **PIN** (vom Gerät erzeugt, siehe unten), danach **Bearer-Token**. Keine Standardpasswörter.

| Endpunkt | Token nötig? |
|---|---|
| `GET /api/v1/info` | nein (nötig für Entdeckung und Kopplung) |
| `POST /api/v1/pair` | nein (stattdessen PIN im Body, mit Sperre bei Fehlversuchen) |
| alles andere (REST und WebSocket) | **ja**: Header `Authorization: Bearer <token>` |

`GET /state` braucht das Token ebenfalls (Entscheidung 12).

### `POST /api/v1/pair`

Anfrage:

```json
{ "pin": "483920", "client_name": "Noahs iPhone" }
```

Antwort `200`:

```json
{ "token": "b3f1…(64 Hex-Zeichen)", "device_id": "hydro-a1b2c3" }
```

- Falsche PIN: `401 invalid_pin`. Während einer Sperre: `429 too_many_attempts` mit `retry_after_s` in `error.details` (Sekunden).
- Die App legt das Token im Schlüsselbund ab.
- Token widerrufen: `DELETE /api/v1/pair` (mit dem eigenen Token) → `204`.

**Regeln für PIN und Tokens (v1.5, Entscheidung 36):**
- **PIN:** 6 Ziffern, beim ersten Start zufällig erzeugt, im Gerät gespeichert und seriell ausgegeben. Nie im Quelltext oder in `secrets.h`.
- **Neue PIN:** BOOT-Taste im laufenden Betrieb 10 s halten. Das löscht auch alle Tokens.
- **Sperre:** nach 5 Fehlversuchen 60 s. Danach sperrt jeder weitere Fehlversuch sofort wieder, jeweils doppelt so lange, höchstens 1 h. Der Zähler übersteht einen Neustart, eine erfolgreiche Kopplung setzt ihn zurück. Bestehende Tokens funktionieren während der Sperre weiter.
- **Höchstens 8 Tokens:** Ein neues ersetzt das am längsten unbenutzte. Gespeichert wird nur der Hash.
- **`401 unauthorized`** nur bei wirklich unbekanntem Token, denn die App löscht ihres dann.
- **Restrisiko, akzeptiert für den Eigengebrauch:** Ohne TLS kann jemand im selben WLAN das Token mitlesen oder mit einem nachgeahmten Gerät abfangen und Befehle senden. Schutz bleiben die harten Grenzen (Abschnitt 6). **Nie** per Portfreigabe ins Internet stellen. Vor einer Weitergabe neu bewerten.

---

## 3. `GET /api/v1/info` (ohne Token)

Kleine, statische Gerätebeschreibung für Bonjour-Treffer und Kompatibilitätsprüfung.

```json
{
  "device_id": "hydro-a1b2c3",
  "device_name": "Hydro Balkon",
  "api_version": 1,
  "firmware_version": "0.1.0",
  "pairing_required": true
}
```

Die App verbindet nur, wenn `api_version` ihr bekannt ist.

---

## 4. `GET /api/v1/state`

Momentaufnahme. **Identisch** mit dem `data`-Objekt der WebSocket-Nachricht `state` (Abschnitt 7), damit die App ein Modell für beides nutzt.

```json
{
  "time_utc": "2026-12-14T10:15:30Z",
  "time_source": "ntp",
  "time_valid": true,
  "uptime_s": 86412,
  "measurements": {
    "air_temp_C": 22.4,
    "air_humidity_pct": 55.1,
    "lux": 12000,
    "water_temp_C": 26.4,
    "ec_mS_cm": 1.62,
    "ph": null,
    "level_pct": 78,
    "air_pressure_hpa": 1013.2,
    "water_level_pct": null
  },
  "sensor_status": {
    "air_temp_C": "ok",
    "air_humidity_pct": "ok",
    "lux": "ok",
    "water_temp_C": "ok",
    "ec_mS_cm": "ok",
    "ph": "not_installed",
    "level_pct": "ok",
    "air_pressure_hpa": "ok",
    "water_level_pct": "not_installed"
  },
  "actuators": {
    "circulation": {
      "on": true,
      "mode": "auto",
      "reason": "schedule",
      "since_utc": "2026-12-14T05:00:00Z",
      "remaining_s": null
    },
    "dosing": {
      "state": "idle",
      "job_id": null,
      "remaining_ml": 0,
      "dosed_last_hour_ml": 2.0,
      "dosed_today_ml": 6.0,
      "calibrated": true
    }
  },
  "auto_dosing": {
    "state": "waiting_mix",
    "reason": null,
    "next_check_utc": "2026-12-14T10:20:00Z",
    "last_dose_utc": "2026-12-14T10:15:05Z",
    "dosed_today_ml": 6.0
  },
  "climate": {
    "state": "idle",
    "reason": null,
    "effect": "none"
  },
  "alarms": [
    {
      "code": "water_temp_C_high",
      "severity": "warning",
      "since_utc": "2026-12-14T09:50:00Z",
      "value": 26.4,
      "limit": 26.0
    }
  ],
  "device": {
    "wifi_rssi_dBm": -61,
    "ip": "192.168.1.42",
    "sd_ok": true,
    "sd_free_MB": 14210,
    "heap_free_kB": 142
  }
}
```

Felderklärung:

- `time_source`: `ntp` · `rtc` (DS3231 als Fallback; in der Budget-Liste nur optional) · `none`. Einmal abgeglichen, bleibt `time_valid` bis zum nächsten Neustart `true`, auch ohne WLAN (v1.5). Bei `none` ist `time_valid` `false`; Zeitstempel sind dann nicht verwertbar, die App zeigt einen Hinweis und nutzt für Verläufe ihre eigene Uhr nicht.
- `actuators.circulation.on`: immer der wirkliche Zustand der Pumpe.
- `actuators.circulation.mode`: `auto` (Zeitplan) · `on` (von Hand an) · `off` (von Hand pausiert) · `failsafe` (Uhrzeit ungültig, Notrhythmus). Rangfolge: Abschnitt 6.
- `actuators.circulation.reason`: die Regel, die gerade entscheidet: `schedule` · `manual` · `failsafe` · `dry_run_protection` (Tank leer oder Füllstand unklar, Vorrang vor jedem `mode`) · `dosing` (**neu in v1.5**: läuft wegen einer Dosis oder ihrer Mischzeit).
- `actuators.circulation.remaining_s` (**optional**, additiv seit v1.5): Restdauer der Pause in ganzen Sekunden, nur bei `mode: off`, sonst `null`. Bewusst eine Dauer und kein Zeitpunkt, damit sie auch ohne Uhrzeit stimmt.
- `actuators.dosing.state`: `idle` · `running` · `blocked` (**nur** Stundenmenge ausgeschöpft, Alarm `dosing_limit_reached`). Andere Sperren melden `idle`. `job_id` ist nur bei `running` gesetzt, sonst `null` (v1.5).
- `auto_dosing` (**optional**, additiv seit v1.2; fehlt bei älteren Geräten = App zeigt nichts): Zustand der automatischen Düngung (Einstellungen: Abschnitt 8). `state`: `off` (ausgeschaltet oder Parameter nicht vollständig gesetzt) · `idle` (Wert im Bereich, nichts zu tun) · `waiting_mix` (Dosis gegeben, Wartezeit zur Durchmischung, `next_check_utc` = Ende der Wartezeit) · `dosing` (Pumpe läuft für eine automatische Dosis) · `blocked` (gesperrt, `reason` gesetzt). `reason` nur bei `blocked`, sonst `null`: `sensor_error` (EC-, pH- oder Füllstandssensor meldet Fehler) · `stale_value` (Messwert veraltet) · `out_of_range` (Messwert fehlt, ist nicht plausibel oder über dem Messbereich) · `ph_out_of_range` (pH außerhalb `ph_guard`) · `alarm_active` (kritischer Alarm aktiv, auch `failsafe_active`; `level_empty` meldet stattdessen `tank_empty`, ein Fehler am Füllstand `sensor_error`) · `tank_empty` · `pump_off` (Pumpe von Hand pausiert, bei `dosing.require_circulation`; die Pause eines Zyklus ist seit v1.5 **keine** Sperre) · `wifi_lost` (**neu in v1.5**: WLAN länger als 10 min weg) · `not_calibrated` · `rate_limit` (`max_doses_per_hour`, `dosing.max_per_hour_ml` oder `dosing.min_interval_s`) · `daily_limit` (`max_ml_per_day` oder harte Tagesgrenze). **Unbekannte Gründe zeigt die App als allgemeine Pause.** `next_check_utc` nur bei `waiting_mix`, sonst `null`; `last_dose_utc` `null`, solange es heute keine automatische Dosis gab. `dosed_today_ml` zählt **alle** Dosierungen des Tages (wie `actuators.dosing.dosed_today_ml`). `actuators.dosing.state` bleibt unverändert (`running` auch bei automatischer Dosis).
- `air_pressure_hpa`, `water_level_pct` (**optional**, additiv seit v1.4): fehlen die Felder (älteres Gerät), gelten sie als `null` mit Status `not_installed`; die App blendet die Anzeige aus. `level_pct` (Schwimmer) bleibt der Trockenlaufschutz; liefert `water_level_pct` Status `ok`, darf die App ihn in der Prozentanzeige nehmen.
- `climate` (**optional**, additiv seit v1.4; fehlt bei älteren Geräten = App behandelt es als `off`, `reason: sensor_missing`): Zustand der Klimaautomatik (Einstellung `climate_control`, Abschnitt 8). `state`: `off` (aus oder kein Klimasensor) · `idle` (Werte im Rahmen) · `adjusting` (Automatik greift ein) · `blocked` (möchte eingreifen, darf nicht). `reason` und `effect` sind **Schlüsselwörter, keine Freitexte**, `null` erlaubt. Vorschlag `reason`: `sensor_missing`, `disabled`, `too_warm`, `too_cold`, `too_humid`, `too_dry`, `dry_run_protection`, `failsafe`. Vorschlag `effect`: `pump_cycle_shortened`, `pump_cycle_extended`, `none`. **Unbekannte Schlüssel zeigt die App generisch an.** Regelzahlen sind offen (legt Noah mit der Firmware fest).
- `alarms[].code`: `<messgröße>_low`, `<messgröße>_high` (Schwellwert aus den Einstellungen), `sensor_error:<messgröße>`, `level_empty`, `dosing_limit_reached`, `sd_error`, `time_not_set`, `failsafe_active`. `severity`: `info` · `warning` · `critical`. Die Firmware darf Codes ergänzen, **unbekannte Codes müssen als generische Warnung angezeigt werden**.

**Alarme (v1.5, Entscheidung 56):**

| Schweregrad | Codes |
|---|---|
| `critical` | `level_empty`, `failsafe_active`, `sensor_error:level_pct` |
| `warning` | `<messgröße>_low`, `<messgröße>_high`, übrige `sensor_error:*`, `dosing_limit_reached`, `sd_error`, `time_not_set` |

- Die drei kritischen Alarme kommen sofort. Alle Messwert-Alarme kommen erst nach mehreren Messungen in Folge und enden erst, wenn der Wert mit Abstand wieder im Bereich liegt. Anzahl und Abstand: **offen**.
- `level_pct_low` entfällt, solange `level_empty` aktiv ist.
- `dosing_limit_reached` nur bei einer echten Mengengrenze (Stunde oder Tag).

**Pflichtfelder in `/state`** (nie weglassen, nie `null`, sonst kann die App den ganzen Zustand nicht lesen):

| Bereich | Felder |
|---|---|
| oberste Ebene | `time_utc`, `time_source`, `time_valid`, `uptime_s`*, `measurements`, `sensor_status`, `actuators`, `alarms` (darf leer sein), `device` |
| `circulation` | `on`, `mode`, `reason`, `since_utc` |
| `dosing` | `state`, `remaining_ml`, `dosed_last_hour_ml`, `dosed_today_ml`, `calibrated` |
| je Alarm | `code`, `severity`, `since_utc` |
| `device` | `wifi_rssi_dBm`*, `ip`, `sd_ok`, `sd_free_MB`*, `heap_free_kB`* |
| `auto_dosing`, falls vorhanden | `state`, `dosed_today_ml` |
| `climate`, falls vorhanden | `state` |

\* ganze Zahl. `null` ist erlaubt bei Messwerten, `job_id`, `remaining_s`, `reason` und `effect` (in `auto_dosing` und `climate`), `next_check_utc`, `last_dose_utc`, `value` und `limit` eines Alarms. Nie `NaN` senden.

---

## 5. `GET /api/v1/history`

Verlaufsdaten von der microSD des ESP32, serverseitig zusammengefasst. (Entschieden am 2026-12-21: mit microSD.)

### Parameter (Query)

| Parameter | Pflicht | Bedeutung |
|---|---|---|
| `from` | ja | Beginn, UTC ISO 8601 (inklusive) |
| `to` | ja | Ende, UTC ISO 8601 (exklusive) |
| `res` | nein | **Bucket-Breite in Sekunden** (ganzzahlig, `res_s`). Die Firmware mittelt alle Rohwerte eines Buckets. Fehlt `res`, wählt die Firmware den kleinsten Wert, der höchstens 500 Punkte ergibt |
| `fields` | nein | Kommagetrennte Messgrößen aus Abschnitt 1, Standard: alle installierten |

### Regeln für `res` und Punktzahl

- Harte Obergrenze: **1000 Punkte** pro Antwort. Würde `(to − from) / res` mehr ergeben, **erhöht die Firmware `res` selbst** und meldet den tatsächlich verwendeten Wert im Feld `res_s` zurück (die App darf sich nicht auf den angefragten Wert verlassen).
- Kleinster möglicher Wert = Rohintervall der Aufzeichnung (`logging.interval_s`, Abschnitt 8). Kleinere `res` werden darauf angehoben.
- Empfehlung für die App (Phase 4), Punktzahl-Ziel etwa 500:

| Zeitraum | `res` (s) | Punkte |
|---|---|---|
| 1 h | 10 | 360 |
| 24 h | 300 | 288 |
| 7 d | 1800 | 336 |
| 30 d | 3600 | 720 |

- Die App darf zusätzlich selbst per LTTB weiter ausdünnen (Hintergrundthread). Die Firmware liefert **kein** LTTB.

### Antwort `200`

```json
{
  "from_utc": "2026-12-14T00:00:00Z",
  "to_utc": "2026-12-14T01:00:00Z",
  "res_s": 300,
  "fields": ["water_temp_C", "ec_mS_cm"],
  "points": [
    {
      "t_utc": "2026-12-14T00:00:00Z",
      "water_temp_C": { "avg": 21.0, "min": 20.9, "max": 21.1 },
      "ec_mS_cm":     { "avg": 1.62, "min": 1.60, "max": 1.64 }
    },
    {
      "t_utc": "2026-12-14T00:05:00Z",
      "water_temp_C": { "avg": 21.1, "min": 21.0, "max": 21.2 },
      "ec_mS_cm":     null
    }
  ]
}
```

- `t_utc` = **Beginn** des Buckets, aufsteigend sortiert, ohne Lücken in der Indexierung; Buckets ohne Daten erscheinen als `null` je Messgröße (die App zeichnet dann eine Lücke).
- Antwort wird vom ESP32 per Chunked Transfer gestreamt; die App liest sie als Ganzes.
- Fehler: `400 invalid_range` (`from ≥ to`, Spanne > 366 d), `400 invalid_field`, `503 sd_unavailable`.

### `GET /api/v1/events`

Ereignisliste (Alarme, Dosierungen, Umschaltungen) für eine Log-Ansicht.

Parameter: `from`, `to` (wie oben), `limit` (Standard 100, max. 500). Neueste zuerst.

```json
{
  "events": [
    {
      "id": "e-000118",
      "t_utc": "2026-12-14T07:00:03Z",
      "type": "dosing_finished",
      "data": { "job_id": "d-0042", "dosed_ml": 2.0, "source": "schedule", "aborted": false, "reason": null }
    }
  ]
}
```

Ereignistypen: Abschnitt 7.

---

## 6. `POST /api/v1/control`

Alle Befehle sind ein JSON-Objekt mit `command` und einer vom Client erzeugten `request_id` (UUID-String). **Idempotent:** wiederholt die App dieselbe `request_id` (z. B. nach Timeout), führt die Firmware den Befehl **nicht** erneut aus, sondern liefert die gespeicherte Antwort. Gemerkt werden die letzten 16 erfolgreichen Befehle, die der Dosierung auch über einen Neustart (v1.5). `accepted` ist immer `true`, Ablehnungen kommen als HTTP-Fehler.

### Tauchpumpe (nur EIN/AUS über MOSFET, kein PWM)

```json
{ "request_id": "9f1c…", "command": "circulation_set", "mode": "on" }
```

- `mode`: `on` · `off` · `auto` (zurück zum Zeitplan).
- `on` bleibt aktiv, bis `auto` gesetzt wird oder das Gerät neu startet (dann wieder `auto`).
- `off` ist eine **befristete Pause** (v1.5, Entscheidung 38): optionales Feld `duration_s` (ganze Sekunden, 1 bis 14400 = 4 h, sonst `422 validation_failed`). **Ohne Angabe 3600 s**, auch bei älteren Apps. Danach gilt wieder `auto`. Ein erneutes `off` beginnt die Pause neu. Die Restzeit übersteht einen Neustart, die stromlose Zeit zählt nicht mit. Bei `on` und `auto` wird `duration_s` ignoriert.
- Beispiel Pause: `{ "request_id": "41d0…", "command": "circulation_set", "mode": "off", "duration_s": 1800 }`, Antwort mit `"circulation": { "on": false, "mode": "off", "remaining_s": 1800 }`.
- **Achtung:** Am Ende der Pause läuft die Pumpe ohne Rückfrage wieder an. Bei Arbeiten an Schlauch oder Pumpe den Netzstecker ziehen.
- Antwort `200`: `{ "request_id": "9f1c…", "accepted": true, "circulation": { "on": true, "mode": "on" } }`
- `on` wird mit `409 dry_run_protection` abgelehnt, wenn der Tank leer oder der Füllstand unklar ist (Abschnitt 1).

### Dosierpumpe (ursprünglich Stepper, jetzt DC-Peristaltik: siehe Hinweis)

Die App gibt die Menge in **ml** vor. Die Firmware rechnet über `steps_per_ml` (Abschnitt 8) in Schritte um. Die App kennt keine Schritte.

> **Hardwarehinweis (2026-12-14, Budget-Liste):** Die Dosierpumpe ist jetzt eine **DC-Peristaltikpumpe** (kein Stepper, kein Schrittzähler), geschaltet über einen MOSFET. **Entschieden (Noah, 2026-12-20, `ENTSCHEIDUNGEN.md` Entscheidung 1 = b): 1 Schritt = 10 ms Pumpenlaufzeit.** Das Format bleibt unverändert, `steps_per_ml` = Schritte (je 10 ms) je ml, `dosed_ml` wird aus der Laufzeit berechnet. Die Beispielwerte (140 Schritte/ml, 2000 Schritte Kalibrierlauf = 20 s) passen zu einer Pumpe mit etwa 0,7 ml/s; sie sind **Beispiele, keine Messwerte**.
>
> **Folge für die Kalibrierung (Nachtrag 2026-12-14, Rechnung, nicht gemessen):** Die App startet den Kalibrierlauf mit 2000 Schritten (höchstens `hard_limits.max_calibration_steps`, Beispiel 5000). Bei 1 ms je Schritt sind das nur 2 s (höchstens 5 s), bei etwa 0,7 ml/s also nur etwa 1,4 ml. Der Anlauf des DC-Motors fällt bei so kurzen Läufen stark ins Gewicht, und 1,4 ml lassen sich im Messbecher schlecht ablesen. Deshalb gilt **1 Schritt = 10 ms** (2000 Schritte = 20 s, bei 0,7 ml/s etwa 14 ml im Messbecher, `steps_per_ml` dann etwa 140). Beispiel `estimated_duration_s` für 2,5 ml: 2,5 × 140 × 10 ms = 3,5 s; Kalibrierlauf 20 s. Siehe `ABSTIMMUNG.md`, Eintrag 2026-12-14 (5-V-Umbau).

```json
{ "request_id": "2c7e…", "command": "dosing_start", "volume_ml": 2.5 }
```

Antwort `202 Accepted` (Dosierung läuft asynchron):

```json
{
  "request_id": "2c7e…",
  "accepted": true,
  "job_id": "d-0043",
  "volume_ml": 2.5,
  "estimated_duration_s": 3.5
}
```

Der Verlauf kommt über `state.actuators.dosing` und WebSocket-Ereignisse `dosing_started` / `dosing_finished`.

```json
{ "request_id": "5a90…", "command": "dosing_stop" }
```

bricht den laufenden Job ab; Antwort `200` mit `{ "request_id": "5a90…", "accepted": true, "dosed_ml": 1.1 }` (bisher tatsächlich gefördert, aus Schrittzählung bzw. bei der DC-Pumpe aus der Laufzeit). Läuft kein Job, ist das **kein Fehler**: `200` mit `{ "request_id": "5a90…", "accepted": true, "dosed_ml": 0 }` (idempotent).

Kalibrierlauf (Abschnitt 8 beschreibt den Ablauf):

```json
{ "request_id": "77de…", "command": "dosing_calibrate", "steps": 2000 }
```

Fährt genau diese Schrittzahl, ohne Mengenprüfung gegen `max_single_ml`, aber nur wenn `steps ≤ hard_limits.max_calibration_steps`. Antwort `202` wie bei `dosing_start`, aber ohne `volume_ml`: `{ "request_id": "77de…", "accepted": true, "job_id": "d-0044", "estimated_duration_s": 20 }`.

### Prüfungen der Firmware (verbindlich, die App darf sie nicht ersetzen)

Die Firmware prüft **jede** Dosierung von App, Zeitplan oder Automatik in dieser Reihenfolge, der erste Verstoß zählt:

1. `volume_ml ≥ 0,1` und `≤ dosing.max_single_ml` → sonst `422 volume_out_of_range` (Untergrenze 0,1 ml fest, Entscheidung Noah 2026-12-14).
2. `dosing.max_single_ml ≤ hard_limits.max_single_ml` (fest in der Firmware, nicht per API änderbar).
3. Summe der letzten 60 min plus neue Menge `≤ dosing.max_per_hour_ml` → sonst `409 dosing_limit_reached`.
4. Mindestabstand `dosing.min_interval_s` seit Ende der letzten Dosierung → sonst `409 dosing_too_soon`.
5. Kalibriert (`steps_per_ml > 0`) → sonst `409 not_calibrated`.
6. Keine Dosierung läuft → sonst `409 dosing_busy`.
7. Wenn `dosing.require_circulation`: Pumpe ist nicht von Hand pausiert → sonst `409 circulation_off`. **Eine Zykluspause ist keine Sperre** (v1.5).
8. Tank nicht leer und Füllstand nicht unklar → sonst `409 dry_run_protection`.
9. Uhrzeit gültig → sonst `503 time_not_set` (v1.5).
10. Berechnete Laufzeit `≤ hard_limits.max_run_s` → sonst `422 volume_out_of_range` (v1.5).
11. Tagesmenge plus neue Menge `≤ hard_limits.max_per_day_ml` und Tageslaufzeit unter der Firmware-Grenze (Wert **offen**) → sonst `409 dosing_limit_reached` (v1.5).

`error.details` (optional): `retry_after_s` bei `dosing_too_soon`; `limit_ml`, `used_ml` und `window` (`hour` oder `day`) bei `dosing_limit_reached`.

**Kalibrierlauf:** prüft nur die Schrittgrenze und die Punkte 6 bis 9. Er braucht keine laufende Pumpe. Er zählt nicht in die Stundenmenge, aber in Tagesmenge und Tageslaufzeit (v1.5), wird selbst jedoch nicht durch die Tagesgrenze gesperrt.

### Ablauf, Konto und Abbruch einer Dosis (v1.5, Entscheidungen 39 bis 41)

- **Pumpe:** Ist `require_circulation` an, schaltet jede Dosis (App, Zeitplan, Automatik) die Tauchpumpe selbst ein, falls sie steht. Sie läuft bis zum Ende der Mischzeit, `reason: dosing`.
- **Mischzeit:** `auto_dosing.mix_wait_s`, sonst eine Firmware-Konstante (**offen**). Sie zählt nach **jeder** Dosis und nur bei laufender Pumpe, nach einem Neustart beginnt sie neu. Vorher gibt es keine automatische Dosis.
- **Laufzeitgrenze:** `max_run_s` gilt unabhängig von `steps_per_ml` und wird zusätzlich durch einen eigenen Timer durchgesetzt. Für den Kalibrierlauf gilt stattdessen `max_calibration_steps`.
- **Konto:** Die volle Menge wird **vor** dem Einschalten dauerhaft verbucht und danach auf die geförderte korrigiert. Einen Neustart überstehen: Dosen der letzten 60 min, Tagesmenge und Tageslaufzeit, Ende der letzten Dosis, `request_id` der Dosierbefehle, Tag der letzten Ausführung je Zeitplanzeile.
- **Neustart während einer Dosis:** Sie zählt voll, wird **nie** fortgesetzt und endet mit `aborted: true`, `reason: restart`.
- **Abbruch:** sofort bei leerem Tank oder unklarem Füllstand, bei Pause von Hand (wenn `require_circulation`), bei ungültiger Uhrzeit und bei `dosing_stop`. Ein WLAN-Ausfall bricht eine laufende Dosis nicht ab.
- **Vor dem ersten Dünger** müssen die Beispielwerte in `hard_limits` durch berechnete ersetzt sein: erlaubter EC-Sprung × kleinstes Volumen ÷ EC-Anstieg je ml. Bis dahin nur mit Wasser dosieren.

Bestätigungsdialog („wirklich 2,5 ml dosieren?“) ist Sache der App (Phase 5), nicht der API.

### Rangfolge der Tauchpumpe und Failsafe (v1.5, Entscheidung 34)

Es gilt immer die erste zutreffende Regel:

1. **Tank leer oder Füllstand unklar:** Pumpe **AUS**, `reason: dry_run_protection`, ohne Ausnahme. `mode` bleibt unverändert.
2. **Von Hand pausiert** (`mode: off`): Pumpe **AUS**, `reason: manual`, auch ohne gültige Uhrzeit.
3. **Von Hand an** (`mode: on`): Pumpe **AN**, `reason: manual`.
4. **Zeitplan** (`mode: auto`), solange `time_valid` `true` ist, **auch ohne WLAN**. Eine Dosis samt Mischzeit schaltet zusätzlich ein (`reason: dosing`).
5. **Uhrzeit ungültig:** `mode: failsafe`, `reason: failsafe`. Notrhythmus nach Betriebszeit, Tag und Nacht: 900 s an, 4500 s aus.

- Nach dem Einschalten wartet das Gerät mit Regel 5 und den Alarmen `failsafe_active` und `time_not_set` bis zu 120 s auf die Uhrzeit. Bis dahin: Pumpe aus, `mode: auto`, `reason: schedule`.
- **WLAN-Ausfall allein ist kein Failsafe.** Dauert er länger als 10 min, ruhen Zeitplan-Dosierung und Automatik, bis das WLAN zurück ist.
- 120 s, 10 min und 900/4500 s sind Startwerte, nicht gemessen.

### Zeitregeln (v1.5, Entscheidung 37)

- Einzige erlaubte Zeitzone ist `Europe/Berlin`. „Heute“ ist der Kalendertag dort.
- Das Gerät fragt die Zeit im Internet und zusätzlich beim Router ab.
- Nach dem ersten Abgleich rechnet es noch offene `since_utc` um. Auf die SD-Karte schreibt es erst mit gültiger Uhrzeit.
- Jede Dosierzeile läuft höchstens einmal je Kalendertag. Verpasste oder abgelehnte Dosen werden nicht nachgeholt. Zeiten, die es bei der Umstellung im Frühjahr nicht gibt, fallen aus; doppelte im Herbst zählen einmal.
- Das 60-min-Fenster der Stundenmenge läuft über die Betriebszeit. Nach einem Neustart gilt im Zweifel, dass keine Zeit vergangen ist.

---

## 7. WebSocket `ws://hydro.local/ws`

Nur für **Live-Daten vom Gerät zur App**. Steuerbefehle gehen immer über REST (klare Antwort, Fehlercodes).

- Verbindung mit Header `Authorization: Bearer <token>` (beim Upgrade-Request). Ohne gültiges Token: `401`, keine Verbindung.
- Alle Nachrichten sind JSON-Textframes mit Hülle `{ "type": …, "seq": n, "data": … }`; `seq` zählt je Verbindung hoch (Lückenerkennung).

| `type` | Richtung | `data` |
|---|---|---|
| `hello` | Gerät → App (direkt nach Verbindung) | `{ "api_version": 1, "state_interval_s": 2 }` |
| `state` | Gerät → App, alle `state_interval_s` (Standard 2 s) | exakt das Objekt aus `GET /state` |
| `event` | Gerät → App, sofort bei Ereignis | siehe unten |
| `ping` | App → Gerät | leer |
| `pong` | Gerät → App (Antwort auf `ping`) | leer |

### Ereignisse (`event`.`data` und `GET /events`)

Form: `{ "id": "e-000119", "type": "<name>", "t_utc": "…", "data": { … } }`. `id` (**optional**, additiv seit v1.5): eindeutig im Gerät, auch über Neustarts, und gleich in WebSocket und `GET /events`.

| `type` | `data` |
|---|---|
| `alarm_raised` | `{ "code": "water_temp_C_high", "severity": "warning", "value": 26.4, "limit": 26.0 }` |
| `alarm_cleared` | `{ "code": "water_temp_C_high" }` |
| `dosing_started` | `{ "job_id": "d-0043", "volume_ml": 2.5, "source": "app" }` |
| `dosing_finished` | `{ "job_id": "d-0043", "dosed_ml": 2.5, "source": "app", "aborted": false, "reason": null }` |
| `auto_dose_started` | `{ "job_id": "d-0044", "volume_ml": 1.0, "ec_mS_cm": 1.31 }` (v1.2) |
| `auto_dose_finished` | `{ "job_id": "d-0044", "dosed_ml": 1.0, "ec_mS_cm": 1.31, "aborted": false, "reason": null }` (v1.2) |
| `auto_dosing_blocked` | `{ "reason": "tank_empty" }` (v1.2, einmal beim Wechsel in `blocked`, Gründe wie in Abschnitt 4) |
| `circulation_changed` | `{ "on": true, "mode": "on", "reason": "manual" }` |
| `settings_changed` | `{ "settings_rev": 8 }` (App lädt Einstellungen neu) |
| `failsafe_entered` / `failsafe_left` | `{}` |

`reason` in `dosing_finished` und `auto_dose_finished` (**optional**, additiv seit v1.5): nur bei `aborted: true`, sonst `null`. `user` · `tank_empty` · `sensor_error` (Füllstand unklar) · `circulation_off` · `time_not_set` · `wifi_lost` · `rate_limit` · `daily_limit` · `not_calibrated` · `busy` · `volume_out_of_range` · `restart`. Unbekannte Gründe zeigt die App allgemein als Abbruch.

`source`: `app` · `schedule` · `calibration`. Automatische Dosierungen erzeugen **nur** `auto_dose_started`/`auto_dose_finished` (kein zusätzliches `dosing_started`/`dosing_finished`); Jobs und Mengen zählen trotzdem in `dosing`.

### Verbindungsverhalten der App

- Kommt **10 s** keine Nachricht (State kommt alle 2 s), gilt die Verbindung als tot → schließen und neu verbinden.
- Reconnect mit Backoff 1 s, 2 s, 4 s, … bis max. 30 s; zwischendurch `GET /state` als Rückfall (Verbindungsstatus im Dashboard: `live` / `nur REST` / `getrennt`).
- Nach jedem (Wieder-)Verbinden einmal `GET /settings` abgleichen, falls `settings_rev` abweicht.
- Die App sendet alle 5 s ein `ping`, wenn sie sonst nichts sendet (Verbindungen im WLAN schlafen sonst ein).

---

## 8. Einstellungen `GET/PUT /api/v1/settings`

Alle Einstellungen liegen **im Gerät** (Zeitpläne laufen auch ohne App; Entscheidung Noah, 2026-12-14). Die App hält nur eine lokale Kopie als Cache.

### `GET` → `200`

(Zahlenwerte sind **Beispiele**, keine Empfehlungen und nicht gegen Hardware geprüft.)

```json
{
  "settings_rev": 7,
  "device_name": "Hydro Balkon",
  "timezone": "Europe/Berlin",
  "thresholds": {
    "air_temp_C":       { "min": 15, "max": 32 },
    "air_humidity_pct": { "min": 30, "max": 85 },
    "water_temp_C":     { "min": 16, "max": 26 },
    "ec_mS_cm":         { "min": 1.0, "max": 1.8 },
    "ph":               { "min": null, "max": null },
    "level_pct":        { "min": 20, "max": null },
    "lux":              { "min": null, "max": null },
    "air_pressure_hpa": { "min": null, "max": null },
    "water_level_pct":  { "min": null, "max": null }
  },
  "dosing": {
    "steps_per_ml": 140,
    "calibration_source": "factory",
    "fertilizer_name": "Herbs-Dünger",
    "factory_steps_per_ml": 140,
    "max_single_ml": 5,
    "max_per_hour_ml": 15,
    "min_interval_s": 60,
    "require_circulation": true
  },
  "hard_limits": {
    "max_single_ml": 10,
    "max_per_hour_ml": 30,
    "max_per_day_ml": 60,
    "max_run_s": 15,
    "max_calibration_steps": 5000
  },
  "schedules": {
    "circulation": [
      {
        "id": "c1", "enabled": true,
        "days": ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
        "start_local": "06:00", "end_local": "22:00"
      },
      {
        "id": "c2", "enabled": false,
        "days": ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
        "start_local": "06:00", "end_local": "21:00",
        "cycle": { "on_s": 900, "off_s": 4500 }
      }
    ],
    "dosing": [
      {
        "id": "d1", "enabled": true,
        "days": ["mon", "wed", "fri"],
        "time_local": "08:00", "volume_ml": 2.0
      }
    ]
  },
  "auto_dosing": {
    "enabled": true,
    "target_ec_mS_cm": null,
    "band_mS_cm": null,
    "dose_ml": null,
    "mix_wait_s": null,
    "max_doses_per_hour": null,
    "max_ml_per_day": null
  },
  "ph_guard": { "min": null, "max": null },
  "climate_control": { "enabled": false },
  "logging": { "interval_s": 10 }
}
```

- `thresholds`: `null` bei `min`/`max` = keine Grenze. Überschreitung erzeugt den Alarm `<messgröße>_low` / `_high`.
- `hard_limits` ist **schreibgeschützt** (fest in der Firmware). Die App benutzt es für Eingabegrenzen (Slider/Stepper). `max_per_day_ml` (harte Tagesmenge) und `max_run_s` (höchste Laufzeit einer Dosis in Sekunden) sind **optional**, additiv seit v1.5. Beide Beispielwerte sind **Platzhalter für Wasser**: 60 ml ist die doppelte Stundengrenze, 15 s sind 10 ml bei angenommenen 0,7 ml/s, gerundet.
- `schedules`: Zeiten sind **lokale Zeit** der `timezone` (IANA-Name, Sommerzeit macht die Firmware). `days`: `mon`…`sun`. Eine Pumpen-Zeile mit `end_local` < `start_local` läuft über Mitternacht. IDs vergibt die App (kurzer String, eindeutig im Gerät); maximal 8 Zeilen je Liste. `start_local` = `end_local` wird mit `422 validation_failed` abgelehnt; steht es trotzdem im Gerät, läuft die Zeile nie (v1.5).
- `schedules.circulation[].cycle` (**optional**, additiv seit v1.1, Beispiel Zeile `c2`): `{ "on_s": int, "off_s": int }`, beide > 0 (Sekunden). Innerhalb des Fensters (`start_local`…`end_local`) schaltet die Pumpe zu Fensterbeginn **an**, läuft `on_s`, pausiert `off_s` und wiederholt das bis Fensterende; am Fensterende ist immer Schluss (auch mitten in `on_s`). **Ohne `cycle` = Dauerbetrieb im Fenster** (Verhalten von v1). Mehrere Zeilen: Die Pumpe läuft, sobald **eine** aktive Zeile „an“ verlangt (ODER). Ältere Geräte/Firmware ignorieren das Feld, die App liest fehlendes `cycle` als Dauerbetrieb. Das Gerät prüft `on_s > 0` und `off_s > 0` (sonst `422 validation_failed`, Feld `schedules.circulation`); **weitere Grenzen** (kürzeste Einschaltzeit, höchste Schaltzahl je Stunde als `hard_limits`) sind **offen** und werden mit der Firmware festgelegt. `actuators.circulation.reason` bleibt `schedule`, auch in den Pausen eines Zyklus.
- `auto_dosing` (**optional**, additiv seit v1.2): automatische Düngung, läuft **im Gerät**. Die Zahlen im Beispiel stehen bewusst auf `null`: **Regelparameter legt Noah gemeinsam mit der Firmware fest**, nichts davon ist festgelegt oder geprüft. Das Gerät dosiert nur, wenn `enabled` `true` ist **und alle** Parameter gesetzt sind (sonst Zustand `off`). Regel (Vorschlag): Liegt `ec_mS_cm` unter `target_ec_mS_cm - band_mS_cm`, gibt das Gerät **eine** Portion `dose_ml` (höchstens `min(dosing.max_single_ml, hard_limits.max_single_ml)`), wartet `mix_wait_s` bei laufender Pumpe, misst neu und wiederholt, bis der Wert wieder im Bereich ist. Gesperrt wird bei den Gründen aus Abschnitt 4; alle Prüfungen aus Abschnitt 6 (`hard_limits`, Mindestabstand, Stundenmenge) gelten zusätzlich und bleiben die letzte Grenze. `max_doses_per_hour` und `max_ml_per_day` schützen vor Leck oder Pumpenfehler; `max_ml_per_day` darf höchstens `hard_limits.max_per_day_ml` sein (v1.5). Änderung per Merge Patch wie `thresholds`; Werte ≤ 0 → `422 validation_failed` (Feld `auto_dosing`).
- `dosing.calibration_source`, `dosing.fertilizer_name`, `dosing.factory_steps_per_ml` (**optional**, additiv seit v1.3; fehlen bei älteren Geräten, dann zeigt die App weder „Werk“ noch „Eigener Dünger“): `calibration_source` ist `factory` (Wert aus dem Werk) oder `user` (vom Nutzer kalibriert); unbekannte Werte liest die App als „unbekannt“. `fertilizer_name`: Name des Düngers, zu dem `steps_per_ml` gehört (höchstens 40 Zeichen, `null` erlaubt), per `PUT` änderbar. `factory_steps_per_ml`: Werkswert (> 0) oder `null` (kein Werkswert), **schreibgeschützt** wie `hard_limits`. **Regeln der Firmware:** ein `PUT` mit anderem `dosing.steps_per_ml` setzt `calibration_source` auf `user`, außer der Wert ist genau `factory_steps_per_ml` (dann wieder `factory`: so geht „Zurück auf Werk“ ohne eigenen Befehl). Dabei setzt das Gerät auch `fertilizer_name` auf den Werksnamen, außer derselbe `PUT` enthält ausdrücklich einen Namen (v1.5, Entscheidung 54). `steps_per_ml` ist `0` (nicht kalibriert, nie `null`) oder liegt zwischen 33 und 1000 (entspricht 3,0 bis 0,1 ml/s), sonst `422 validation_failed` (Feld `dosing.steps_per_ml`, v1.5). Ein `PUT` auf `calibration_source` oder `factory_steps_per_ml` ergibt `422 validation_failed` (Feld `dosing`), ein zu langer Name ebenfalls (Feld `dosing.fertilizer_name`).
- `climate_control` (**optional**, additiv seit v1.4): `{ "enabled": bool }`, Standard `false`. **Keine Regelwerte im Vertrag** (Schwellen und Zyklusänderung legt Noah mit der Firmware fest). Fehlt das Feld = aus. Schreiben wie alle Einstellungen per PUT mit `settings_rev`.
- `ph_guard` (**optional**, additiv seit v1.2): liegt der pH außerhalb `min`/`max` (`null` = keine Grenze), wird **nicht** gedüngt (Grund `ph_out_of_range`). Ohne verbauten pH-Sensor (`sensor_status.ph` = `not_installed`) wirkt die Sperre nicht. Es gibt **keine** pH-Korrektur (kein Dosieren von Säure/Lauge); die App weist nur darauf hin.
- Zeitplan-Dosierungen unterliegen denselben Prüfungen wie manuelle (Abschnitt 6). Wird eine abgelehnt, entsteht ein Event `dosing_finished` mit `dosed_ml: 0` und `aborted: true` sowie dem echten `reason` (Abschnitt 7). Den Alarm `dosing_limit_reached` gibt es dabei nur, wenn wirklich eine Mengengrenze greift (v1.5).
- `logging.interval_s`: Rohintervall der SD-Aufzeichnung (Beispiel 10 s, siehe Abschnitt 11).

**Pflichtfelder in `/settings`** (nie weglassen, nie `null`): `settings_rev`*, `device_name`, `timezone`, `thresholds`, `schedules.circulation`, `schedules.dosing`, `logging.interval_s`*, `hard_limits.max_single_ml`, `.max_per_hour_ml`, `.max_calibration_steps`*, `dosing.steps_per_ml`, `.max_single_ml`, `.max_per_hour_ml`, `.min_interval_s`*, `.require_circulation`. Je Zeile alle Felder außer `cycle`. Falls vorhanden: `auto_dosing.enabled`, `climate_control.enabled`.

\* ganze Zahl, ebenso `on_s`, `off_s`, `mix_wait_s` und `max_doses_per_hour`.

### `PUT` → partielle Änderung

Body = **JSON Merge Patch** (RFC 7396): nur die zu ändernden Felder senden, `null` löscht einen Schwellwert. **Ausnahme:** `schedules.circulation` und `schedules.dosing` sind Arrays und werden jeweils **komplett ersetzt**. Pflichtfeld `settings_rev` = die Revision, auf die sich die App bezieht.

```json
{
  "settings_rev": 7,
  "device_name": "Hydro Küche",
  "thresholds": { "water_temp_C": { "max": 25 } }
}
```

Antwort `200`: die **vollständigen** neuen Einstellungen mit erhöhter `settings_rev`.

- Stimmt `settings_rev` nicht mit dem Gerät überein (jemand anders hat geändert): `409 rev_conflict`, Body: das übliche Fehlerobjekt `error` **plus** das Objekt `settings` auf oberster Ebene mit den aktuellen Einstellungen → App zeigt Konflikt, lädt neu.
- Ungültige Werte: `422 validation_failed` mit `details` (Abschnitt 9). Es wird **nichts** teilweise übernommen. Dazu gehören auch eine andere Zeitzone als `Europe/Berlin`, `min` größer als `max`, Zeiten außerhalb von `HH:mm` und Grenzen über `hard_limits`.
- Nicht über die API änderbar: WLAN-Zugangsdaten (BLE-Provisioning bzw. Hotspot), PIN, OTA, `hard_limits`.

### Kalibrierung der Dosierpumpe (Ablauf)

1. App: `dosing_calibrate` mit `steps: 2000` senden (Pumpe fördert in ein Messgefäß).
2. Nutzer wiegt/misst die geförderte Menge in ml.
3. App rechnet `steps_per_ml = steps / gemessene_ml` und sendet es per `PUT /settings` (`dosing.steps_per_ml`); das Gerät setzt `calibration_source` auf `user` (v1.3).
4. **Zurück auf Werk (v1.3):** App sendet `dosing.steps_per_ml = factory_steps_per_ml`; das Gerät setzt `calibration_source` auf `factory` und den Düngernamen auf den Werksnamen (v1.5).

---

## 9. Fehlerformat

Jeder Fehler hat einen HTTP-Statuscode **und** diesen Body:

```json
{
  "error": {
    "code": "volume_out_of_range",
    "message": "Menge muss zwischen 0,1 und 5 ml liegen.",
    "details": { "field": "volume_ml", "min": 0.1, "max": 5 }
  }
}
```

- `code`: stabiler, maschinenlesbarer Bezeichner (die App wertet **nur den Code** aus und übersetzt selbst in deutsche Texte). `message` ist ein Hinweis für Logs, keine UI-Vorgabe.
- `details`: optional, je Code unterschiedlich.

| HTTP | `code` (Auswahl) | Bedeutung |
|---|---|---|
| 400 | `bad_request`, `invalid_range`, `invalid_field` | Anfrage nicht lesbar / Parameter falsch |
| 401 | `unauthorized`, `invalid_pin` | Token fehlt/ungültig, PIN falsch |
| 404 | `not_found` | Pfad unbekannt |
| 409 | `rev_conflict`, `dosing_busy`, `dosing_too_soon`, `dosing_limit_reached`, `not_calibrated`, `circulation_off`, `dry_run_protection` | Zustand erlaubt den Befehl gerade nicht |
| 422 | `validation_failed`, `volume_out_of_range` | Wert unzulässig (Bereich, Typ, `hard_limits`) |
| 429 | `too_many_attempts` | PIN-Sperre, mit `retry_after_s` |
| 500 | `internal_error` | Firmware-Fehler |
| 503 | `busy`, `sd_unavailable`, `time_not_set` | Gerät vorübergehend nicht in der Lage |

Die App darf unbekannte Codes nicht abstürzen lassen, sie zeigt die HTTP-Klasse und den Code an.

---

## 10. Hinweise für den `MockDeviceClient` (Phase 2)

Damit der Mock und das echte Gerät austauschbar sind (Protokoll `DeviceClient`):

- Modelle entsprechen 1:1 den JSON-Objekten oben; `ph` bleibt `nil` (Status `not_installed`), damit die Dashboard-Kachel einen „nicht verbaut“-Zustand testet.
- Mock simuliert: Tag/Nacht-Verlauf bei `lux` und `air_temp_C`, langsame Drift bei `water_temp_C` und `ec_mS_cm`, `level_pct` sinkt langsam, springt beim Nachfüllen.
- Mock soll **mindestens** diese Fehlerfälle auslösen können: `409 dosing_limit_reached`, `409 dry_run_protection`, `409 rev_conflict`, Timeout, getrennte WebSocket-Verbindung, `sensor_status: error`.
- Mock-`history` erzeugt Daten mit `res_s`-Logik (Anhebung von `res`, Obergrenze 1000 Punkte, `null`-Lücken).
- Ab v1.4 simuliert der Mock `air_pressure_hpa` (langsame Drift) und `water_level_pct` (sinkend) und kann „ohne Sensoren“ und „Sensor ausgefallen“ (`error`, Wert `null`) auslösen; `climate` bleibt ohne Regel `off`/`idle` (Regel erst in M3).
- Kein Mock-Sonderweg: der Mock hält sich an dieselben Prüfungen der Dosierung wie die Firmware (Abschnitt 6).

---

## 11. Offene Punkte (nicht geraten, vor Firmware zu klären)

| Punkt | Warum offen |
|---|---|
| Füllstand: analog (Prozent) oder nur Schaltsensor? | **Seit der Budget-Liste: Schwimmerschalter** an GPIO34 (externer Pull-up nötig), `level_pct` nur 0/100. Die App zeigt standardmäßig „OK/Niedrig“ (umstellbar auf „Prozent“) |
| EC-Skalierung und Temperaturkompensation | Seit der Budget-Liste analoger TDS-Sensor (vorher Atlas EZO-EC mit µS/cm). Er liefert eine Spannung; Umrechnung in `ec_mS_cm`, Temperaturkompensation per `water_temp_C` und Kalibrierung mit Referenzlösung (Stückliste Z1) in der Firmware. Messbereich und Genauigkeit laut Händlerangaben begrenzt (ca. 2 mS/cm, ca. ±10 %), nicht geprüft |
| Pumpendaten (Stromaufnahme, Förderrate) | Dosierdauer (`estimated_duration_s`) und `hard_limits` hängen davon ab. Netzteil **entschieden (46): Hohlstecker, 5 V, mindestens 3 A**, kein USB-C |
| Dosierung nach Laufzeit statt Schritten | Siehe Hardwarehinweis in Abschnitt 6; **entschieden: 1 Schritt = 10 ms** (Noah, 2026-12-20). Offen bleibt: Bei einer DC-Pumpe ist die Mindestmenge 0,1 ml fraglich (Anlaufträgheit, Menge streut stark); evtl. höhere Mindestmenge festlegen |
| Verlauf auf microSD | **Entschieden (2026-12-21): mit microSD.** Modul vorhanden, Karte fehlt |
| Rohintervall der SD-Aufzeichnung | 10 s ist ein Beispiel; bestimmt SD-Verschleiß und kleinste `res` |
| Anzahl gleichzeitiger WebSocket-Clients | Vorschlag 2 (Tokens: 8, entschieden), RAM des ESP32 noch nicht gemessen |
| `ph` | Modell, Schnittstelle und Bestellstand offen (Entscheidung 35); bis zum Einbau bleibt `ph` `null`/`not_installed`. Offen: Plausibilitätsbereich, Kalibrierung, Störung zwischen pH- und EC-Sonde |
| Parameter der Auto-Düngung | Zielwert, Band, Dosis, Mischzeit, Höchstzahl je Stunde, Tagesmenge, `ph_guard`, Alter für `stale_value`: legt Noah mit der Firmware fest (v1.2 nennt nur die Namen) |
| Werte aus v1.5 | EC-Takt, Beruhigungszeit und Schwelle „nahe 0“; Mindestzeit für die Freigabe nach „leer“; Mischzeit ohne Automatik; Tageslaufzeit; Entprellung der Alarme; endgültige `hard_limits`. Alle erst nach Messung |
| Dünger-Vorratsstand | Früher im Diagramm als Produkt-Anforderung erwähnt, in V5 (Budget) ausdrücklich entfallen, kein Sensor; wäre additives Feld (`dosing.reservoir_pct`) |
| Fernzugriff, OTA-Endpunkte, BLE-Provisioning | Nicht Teil von v1; BLE-Protokoll bekommt später eigenen Abschnitt oder eigene Datei |

---

## 12. Änderungsverlauf

| Datum | Version | Änderung |
|---|---|---|
| 2026-12-14 | v1 | Erstfassung (Claude), von Noah freigegeben |
| 2026-12-14 | v1 (präzisiert) | Lücken aus Phase 2 geschlossen (Entscheidung Noah): `rev_conflict` mit `settings` neben `error`; `retry_after_s` in `error.details`; Mindestmenge 0,1 ml; `dosing_calibrate` 202 ohne `volume_ml`; `dosing_stop` ohne Job = 200, `dosed_ml` 0. Keine Formatänderung, nur Klarstellung |
| 2026-12-14 | v1 (Hardwarehinweise) | Budget-Liste 5 V: EC-Quelle jetzt analoger TDS-Sensor, Dosierpumpe jetzt DC-Peristaltik (Vorschlag „1 Schritt = 1 ms“), offene Punkte in Abschnitt 11 ergänzt. **Keine Formatänderung**, nur Hinweise (Claude). Vorschlag wartet auf Noahs Entscheidung |
| 2026-12-14 | v1 (Konsistenz) | Zwischenstand: restliche Stepper-/Atlas-/V4-Hinweise auf V5 gebracht (Grundlage, Füllstand, RTC optional, SD offen, Überschrift Dosierpumpe, Abschnitt 11), Rechnung zum Kalibrierlauf bei 1 ms bzw. 10 ms je Schritt. **Keine Formatänderung** (Claude) |
| 2026-12-14 | v1.1 (additiv) | `schedules.circulation[].cycle` `{on_s, off_s}` optional (Phase 12, von Noah freigegeben). Ohne `cycle` = Dauerbetrieb im Fenster, ältere Geräte bleiben gültig. Grenzen (`hard_limits` für Zyklen) offen (Claude) |
| 2026-12-14 | v1.2 (additiv) | `auto_dosing` (Einstellungen und Zustand), `ph_guard`, Ereignisse `auto_dose_started`/`auto_dose_finished`/`auto_dosing_blocked` (Schritt 13a, von Noah freigegeben). Alle Felder optional, ältere Geräte bleiben gültig; Parameterwerte offen (Claude) |
| 2026-12-20 | v1.3 (additiv) | `dosing.calibration_source` (`factory`/`user`), `dosing.fertilizer_name`, `dosing.factory_steps_per_ml` (Schritt 14a, von Noah freigegeben); Entscheidung 1: **1 Schritt = 10 ms**, Beispielwerte auf 140 Schritte/ml und 3,5 s/20 s umgestellt. Alle neuen Felder optional, ältere Geräte bleiben gültig (Claude) |
| 2026-12-21 | v1.4 (additiv) | Messfelder `air_pressure_hpa` (hPa, BME280) und `water_level_pct` (%, Ultraschall, optional; `level_pct` bleibt Schwimmer/Trockenlaufschutz), Zustand `climate` `{state, reason, effect}`, Einstellung `climate_control` `{enabled}`, `thresholds` für die zwei neuen Felder (Schritt M1, von Noah freigegeben). Alle Felder optional, ältere Geräte bleiben gültig; keine Regelwerte, Alarmcode für Wasserstand bewusst noch nicht festgelegt (Claude) |
| 2026-12-22 | v1.4 (Beispielfehler) | `estimated_duration_s` 25 → 3,5 und 10 → 20 (1 Schritt = 10 ms), `request_id` in der Antwort auf `dosing_stop` (die App verlangt es, die Fixture hat es schon), Kopf und Hinweise auf heutigen Stand. **Keine Formatänderung** (Claude) |
| 2026-12-22 | v1.5 (Verhalten, additiv) | Entscheidungen 34, 36 bis 42, 48, 54 bis 56 (Noah). **Neue optionale Felder:** `duration_s` (`circulation_set`), `circulation.remaining_s`, Ereignis-`id`, `reason` in `dosing_finished`/`auto_dose_finished`, `hard_limits.max_per_day_ml` und `.max_run_s`, `window` in `error.details`. **Neue Werte:** `reason: dosing`, Status `out_of_range`, Sperrgrund `wifi_lost`. **Geändertes Verhalten:** Rangfolge der Pumpe statt Dauerlauf im Failsafe, Pause endet von selbst, Zykluspause sperrt keine Dosis, Dosis-Konto über Neustarts, unklarer Füllstand = leer. Dazu PIN- und Token-Regeln, Zeitregeln, Schweregrade, Pflichtfelder, Beispiel stimmig gemacht (Claude) |
