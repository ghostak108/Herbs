# Roadmap

Stand: 21. Dezember 2026. Dieses Dokument wird bei jedem größeren Schritt aktualisiert.

Legende: ✅ fertig · 🔄 läuft · ⬜ offen

## 1. App (iPhone und Mac)

| Schritt | Inhalt | Stand |
|---|---|---|
| Phase 0–2 | Setup, API-Vertrag v1, Modelle, `DeviceClient`, Mock, Fixtures | ✅ |
| Phase 3–6 | Dashboard, Verlauf (Swift Charts, LTTB), Steuerung, Einstellungen und Kalibrierung | ✅ |
| Phase 7 | Echte Anbindung: Bonjour, REST, WebSocket, PIN-Kopplung | ✅ (gegen Fake-Gerät getestet) |
| Phase 8 | Politur, Gerätetest auf dem iPhone, Ereignisse | ✅ |
| Phase 9–13 | Modus-Schalter, Startbild, einfache Steuerung, Pumpenzyklen, automatische Düngung | ✅ |
| Phase H | Marke **Herbs**, Willkommensseiten, neues Design, Start-Bühne | ✅ |
| Plan Q und Endspurt | Qualitätsrunde, geführte Einrichtung, Pumpe mit Pause-Knopf, Karten „Luft“ und „Licht“ mit Verlaufskurven (nur mit Sensor) | 🔄 (als Nächstes: Pumpe automatisch nach Klima, Zentrale „Anlage läuft von selbst“) |
| Phase 14–17 | Weitere Funktionen, Klimaautomatik der Pumpe, Datenexport | ⬜ |
| Phase 18 | Gesamtabnahme auf allen Geräten, Mac-Fenster | ⬜ |

## 2. Hardware

- [x] Architektur V5: 5 V über USB-C, Ultra-Budget
- [x] Stückliste mit Preisspannen
- [ ] Pumpen auswählen und Teile bestellen
- [ ] Teile vermessen, Pinbelegung gegen Datenblätter prüfen
- [ ] Lochraster-Plan und Aufbau

## 3. CAD und 3D-Druck

- [x] Erste FeatureScripts: Pumpenhalterung, ESP32-Gehäuse
- [ ] Gehäuse für die vollständige 5-V-Elektronik vergrößern
- [ ] Echte Maße der bestellten Teile einarbeiten
- [ ] Testdrucke

## 4. Firmware (ESP32)

Geplant in Phasen F0–F8, siehe [docs/FIRMWARE-WORKFLOW.md](docs/FIRMWARE-WORKFLOW.md).

- [ ] F0/F1: Grundgerüst und Sensoren (auch mit nacktem ESP32 möglich)
- [ ] WLAN, mDNS `hydro.local`, Kopplung per PIN
- [ ] Zeitpläne und Dosierung mit Sicherheitsgrenzen
- [ ] Gemeinsamer Test App ↔ ESP32

## 5. Test

- [ ] Trockentest ohne Wasser
- [ ] Test mit Wasser statt Dünger
- [ ] Dauertest
- [ ] Erst danach: Dünger

## 6. Später

BLE-Provisioning, Updates über WLAN (OTA), Android-Fallback über ein Web-Dashboard, Fernzugriff.
