# Roadmap

Stand: 25. Dezember 2026. Dieses Dokument wird bei jedem größeren Schritt aktualisiert.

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
| Zuverlässigkeit | Gesamtprüfung mit neuem Arbeitsplan, Verbindung und Gerätewechsel abgesichert, alte oder unlesbare Werte nie als „live“, eindeutige Ereignisse, Fake-Gerät für Tests am echten iPhone | ✅ (gegen Fake-Gerät und Mock geprüft) |
| Redesign | Neue Farben hell und dunkel, Start, Pflege, Verlauf, Meldungen, Einstellungen und Hilfe neu, Entwicklermodus aufgeräumt, ab iOS 26 und macOS 26 | 🔄 (als Nächstes: Feinschliff und Schlussprüfung) |
| Phase 14–17 | Weitere Funktionen, Klimaautomatik der Pumpe, Datenexport | ⬜ |
| Phase 18 | Gesamtabnahme auf allen Geräten, Mac-Fenster | ⬜ |

## 2. Hardware

- [x] Architektur V5: 5 V über USB-C, Ultra-Budget
- [x] Stückliste mit Preisen
- [x] Tauchpumpe ausgewählt, Pinbelegung gegen Datenblätter geprüft
- [x] Versorgung überarbeitet: 5-V-Netzteil mit Hohlstecker und Sicherung statt USB-C
- [ ] Fehlende Teile bestellen
- [ ] Teile vermessen
- [ ] Lochraster-Plan und Aufbau

## 3. CAD und 3D-Druck

- [x] Erste FeatureScripts: Pumpenhalterung, ESP32-Gehäuse
- [x] Erster Turm gedruckt
- [ ] Neuer Tank (V2)
- [ ] Elektronikbox neben dem Turm
- [ ] Echte Maße der bestellten Teile einarbeiten
- [ ] Passringe und Dichtprobe

## 4. Firmware (ESP32)

Regeln und Stand: [docs/FIRMWARE-WORKFLOW.md](docs/FIRMWARE-WORKFLOW.md). Der Quelltext ist noch nicht in diesem Repo.

- [x] Grundgerüst, Zeitpläne und Zeitzone (39 Tests am Mac, noch nicht auf dem Board)
- [x] Einstellungen, Alarme, Gerätezustand und Dosierlogik mit Grenzen (137 Tests am Mac, noch nicht auf dem Board)
- [ ] Sensoren am Board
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
