# H11d – Startbühne (Entwurf von Noah freigegeben, 2026-12-15)

> **Überholt durch C54 (2026-12-23):** Kärtchen, Dekor und Himmelsfarben gelten nicht mehr, siehe `c54-skizzen.html` (Richtung A). Pflanze und Topf gelten weiter.

**Referenz zum Ansehen:** `h11d-startbuehne-skizze.html` (im Browser öffnen: 4 Zustände × hell/dunkel). Noah über diese Richtung: „wirklich schön“. Die Skizze ist die **Vorlage** für den Bau, kein Pixelmaß; im Bau wird sie als SwiftUI-Zeichnung nachgebaut (`Path`/`Canvas`, keine Bilder, keine Pakete).

## Was Noah entschieden hat

- **Richtung „Randlose Bühne“** (von drei Richtungen gewählt): Der Start-Kopf ist eine einzige Fläche **ohne Karten-Rahmen**, die bis an die Ränder läuft (auch hinter die Statusleiste). Die Werte (Wasser, Nährstoffe, Temperatur) stehen erst **unter der Falz**, beim Runterscrollen.
- **Gefallen:** Verlauf als Hintergrund, der mit dem Zustand die Farbe wechselt; Werte weiter unten; Hintergrund mit vielen kleinen Zeichnungen (Wellen, Blattsilhouetten, Zweige, Punkte, Funkeln).
- **Abgelehnt:** gestrichelte Hülle (Bogenfenster) um die Pflanze; die erste einfache Pflanze (zu hässlich).
- **Noch nicht entschieden:** Tageszeit-Hauch (`daypart`). Empfehlung: **streichen** (der Zustandsverlauf übernimmt die Färbung, zwei Färbungen konkurrieren). Noah bestätigt das im Bau-Chat mit einem Wort.

## Aufbau (von oben nach unten, alles in EINER ScrollView, Container bleibt immer gleich)

1. **Bühne** (etwa 68-70 % der sichtbaren Höhe, wächst mit dem Fenster, bei größter Schrift gedeckelt): Zustandsverlauf von oben nach unten, darin Hintergrunddekor, kleiner Schriftzug „Herbs“ oben links, die Pflanze im Topf unten zentriert.
2. **Kärtchen** (Papierfarbe `HerbsPaper`, Rand 1 pt in Ink bei 25 %, Radius 16) überlappt den unteren Rand der Bühne: Satz (`summary.headline`, `herbsHero`-Schrift), darunter `StatusBadge`; bei „Jetzt handeln“ (und wenn `summary.hint` vorhanden) steht der **Hinweis als zweite Zeile direkt im Kärtchen**, damit nichts Wichtiges nur unter der Falz steht.
3. **Falz-Hinweis** („Werte“ mit kleinem Pfeil nach unten) am unteren Rand der Bühne, nur ein Wort, kein Textballast.
4. Darunter wie bisher: weitere Alarmkarten, `blockedCard`, `BalancedGrid` mit den Wertekarten.

## Pflanze (Handstrich-Stil, 5 Stängel, buschig)

- Topf: Terrakotta (`#C9805A` hell / `#B8683F` dunkel), bauchiger Körper, **mintfarbenes Band** (`#CDE9DA` / `#5FA88A`), Rand oben mit Glanzlinie, Glanzstreifen, **Untersetzer** und Bodenschatten.
- 5 Stängel (Endpunkte in der Skizze: `[-64,-110] [64,-106] [-36,-150] [38,-146] [0,-168]` in einem Raum von 230 × 240), je **4 Blätter plus Spitzenblatt**; Blätter wechseln die Seite, nach oben kleiner.
- **Blatt:** Eiform (`M0 0 C12 -8 16 -27 0 -44 C-16 -27 -12 -8 0 0Z`), **linke Hälfte heller**, helle Mittelrippe, dunkle Kontur (`#14301F` hell, `#08170F` dunkel). Die Blattform des Herbs-Logos (`herbsLeafPath`) bleibt die Basis; die Skizze nähert sie nur an: im Bau `herbsLeafPath` verwenden, wo es passt.
- Zustände: gut = frisches Grün, aufrecht; Hinweis = leicht gesenkt (`d` 14); Jetzt handeln = hängend (`d` 34) und gelblich; unbekannt = grau, leicht gesenkt.

## Farben (Zustandsverlauf, oben → unten)

| Zustand | hell | dunkel | Pille (Fläche / Text, hell) | Pille (dunkel) | Dekor-Symbole |
|---|---|---|---|---|---|
| gut | `#CFE8D5` → `#F7F4E4` | `#1E5C40` → `#0E2A1F` | 14 % `#1E7F52` / `#1E7F52` | 20 % `#66BB6A` / `#66BB6A` | Funkelkreuze |
| Hinweis | `#F3E6BE` → `#F7F4E4` | `#3B4A26` → `#0E2A1F` | 16 % `#A06E00` / `#7A5200` | 20 % `#F0BE50` / `#F0BE50` | Tropfen |
| Jetzt handeln | `#F3CDB8` → `#F7F4E4` | `#5A2E24` → `#0E2A1F` | 16 % `#B43C28` / `#A02E1C` | 20 % `#FF8C6E` / `#FF8C6E` | Tropfen |
| unbekannt | `#E3E6E0` → `#F7F4E4` | `#2A3A33` → `#0E2A1F` | 14 % `#4A5A50` / `#4A5A50` | 18 % `#B5C4BA` / `#B5C4BA` | keine |

Die Pillen sollen im Bau über das bestehende `StatusBadge` laufen (bereits im Kontrasttest). **Neue Farben aus dieser Tabelle** (Verläufe, Dekor) sind Code-Dekor ohne Text darauf und brauchen keinen Kontrasttest; Text liegt nur auf dem **Papier-Kärtchen** (`HerbsPaper` mit `HydroInk`, schon geprüft). Wer zusätzlich Text auf den Verlauf legt, muss den Kontrasttest erweitern.

## Hintergrunddekor (alles mit niedriger Deckkraft, damit nichts vom Satz ablenkt)

- **3 Wellenschichten** (gefüllt, Töne des Zustands, Deckkraft hell 10/14/20 %, dunkel 7/10/14 %), eine helle Welle weiß 40 % (hell) bzw. 5 % (dunkel).
- **5 große Blattsilhouetten**, an den Rändern angeschnitten (Skalierung 2,2 bis 3,4), im Ton des Zustands.
- **4 Zweige als Umriss** (Stiel mit je 3 kleinen Blättchen, Deckkraft 50 %), **9 Punkte** (30 %), **6 Symbole** (Funkelkreuz oder Tropfen, 50 %).
- Positionen sind fest (keine Zufallszahlen), damit Standbild und Tests stabil bleiben. Maßeinheit relativ zur Bühnenbreite, nicht in festen Punkten.

## Leitplanken für den Bau (aus `APP-AUSBAU.md`, H11d)

- Hauptaussage (Satz + Pille + Hinweis) für VoiceOver als **ein** Element zuerst; Bühne und Dekor `accessibilityHidden(true)`.
- **Keine bedingte ScrollView** (Inhalt wechseln, Container bleibt); Layout und Knöpfe springen nicht (H11a); `Frontend/Tests/run-layout-rules.sh` vor dem Commit.
- Bühne bei größter Schrift deckeln; Kärtchen wächst nach unten; Falz darf dann höher rutschen.
- Standbild, keine Dauerbewegung (Bewegung kommt erst in H11c2 und muss „Bewegung reduzieren“ achten).
- Nur SwiftUI, keine Pakete/Bilder, kein API-Change; Dunkelmodus hell/dunkel/größte Schrift im Simulator prüfen.
- Stimmungen testen: `HomeView` **nicht** dauerhaft ändern; vorübergehend ändern, ansehen, mit `git checkout` zurücknehmen (die Stimmungen hängen an echten Daten, das Mock-Menü ändert sie nicht).
- App klein halten: Zeilenbilanz nennen; `PlantHero.swift` wird größer (neue Pflanze plus Dekor), dafür entfallen Karte und `hero(_:)`-Rahmen in `HomeView`. Wenn der Schritt zu groß für Sonnet wird: in **H11d1** (Bühne, Verlauf, Kärtchen, Falz in `HomeView`) und **H11d2** (Pflanze und Dekor neu zeichnen) schneiden.
