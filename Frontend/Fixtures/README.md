# Fixtures

JSON-Beispiele aus `API.md` v1 (Referenz für App **und** Firmware). `rest/` = REST-Antworten und -Anfragen, `errors/` = Fehlerbodies (Abschnitt 9), `ws/` = WebSocket-Nachrichten (Abschnitt 7). Geprüft durch `Frontend/Tests/run-decode-tests.sh`.

Nicht wörtlich aus `API.md`, sondern **ergänzt** (so gewählt, dass sie dem Vertrag nicht widersprechen):

| Datei | Zweck |
|---|---|
| `rest/state_degraded.json` | Sonderfälle: `null`-Werte, Status `error`/`missing`/`stale`, Failsafe, unbekannter Alarmcode und Severity, unbekannte Zusatzfelder |
| `errors/rev_conflict.json` | Objekt `settings` auf oberster Ebene neben `error`. War in Phase 2 ein Vorschlag, seit Phase 5 **von Noah entschieden** und in `API.md` Abschnitt 8 eingetragen |
| `errors/too_many_attempts.json` | `retry_after_s` in `error.details`. War in Phase 2 ein Vorschlag, seit Phase 5 **entschieden** (`API.md` Abschnitt 2) |
| `errors/unknown_code.json`, `ws/unknown_type.json` | Unbekannte Codes/Typen dürfen die App nicht abstürzen lassen |
| `rest/control_*`, `ws/event_*` (außer den Beispielen aus Abschnitt 7), `ws/ping`, `ws/pong` | aus den Beispielzeilen der Abschnitte 6 und 7 zu vollständigen Nachrichten ergänzt |

`rest/settings_auto.json`, `rest/state_auto*.json`, `ws/event_auto_*.json` (API v1.2): Die Zahlen der Auto-Düngung (Ziel, Band, Dosis, Mischzeit, Grenzen, pH-Bereich) sind **Platzhalter**, nicht festgelegt und nicht gemessen.

`rest/pair_response.json`: Token ist ein ausgedachter Platzhalter, kein echtes Token.

`rest/state_climate*.json`, `rest/settings_climate.json` (API v1.4): Luftdruck, Wasserstand, `climate`, `climate_control`; `state_climate_sensor_error.json` mit ausgefallenem Klimasensor. Die älteren Fixtures bleiben bewusst ohne die neuen Felder (älteres Gerät).

Bestand: 42 Dateien (`rest/` 24, `errors/` 6, `ws/` 12), alle im Decode-Test. Neue Fixture ⇒ Eintrag in `Frontend/Tests/DecodeTests/main.swift` ergänzen.

Hinweis Hardware (Stand 2026-12-14, 5-V-Budget-Liste): Die Beispielwerte zur Dosierung sind **Beispiele**, keine Messwerte. Seit 2026-12-20 (Entscheidung 1 = 1 Schritt = 10 ms, API v1.3): `steps_per_ml` 140, `estimated_duration_s` 3,5 (2,5 ml) bzw. 20 (Kalibrierlauf 2000 Schritte). `rest/settings.json` trägt die v1.3-Felder (Werk), `rest/settings_user_calibration.json` die Nutzerkalibrierung, `rest/settings_cycle.json` bewusst keine (älteres Gerät).

Stand: 2026-12-14 · Zuletzt bearbeitet: Claude (Zwischenstand)
