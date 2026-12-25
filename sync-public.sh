#!/usr/bin/env bash
# sync-public.sh – kopiert freigegebene Teile aus dem privaten Arbeitsordner in dieses Repo.
#
# Sicherheitsprinzip:
#   * Der private Projektordner wird NUR GELESEN, nie verändert.
#   * Es gilt eine POSITIVLISTE: nur was unten steht, wird veröffentlicht.
#     Neue Dateien im Arbeitsordner bleiben automatisch privat.
#   * Danach läuft eine Prüfung auf Secrets, Mailadressen und persönliche Pfade.
#     Bei einem Treffer bricht das Skript ab und committet/pusht nichts.
#   * Das Skript committet und pusht NIE selbst.
#
# Aufruf:  ./sync-public.sh            (kopieren + prüfen + Änderungen anzeigen)

set -euo pipefail

SRC="${HERBS_SRC:-/Users/ghostak/Hydroponik Anlage/HYDROPONIC PROJEKT}"
DST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

[ -d "$SRC/.git" ] || { echo "Quelle nicht gefunden: $SRC" >&2; exit 1; }

RSYNC=(rsync -a --delete
  --exclude='.DS_Store' --exclude='xcuserdata/' --exclude='DerivedData/'
  --exclude='build/' --exclude='.build/' --exclude='*.xcuserstate' --exclude='.ruff_cache/')

echo "→ Quelle: $SRC"
echo "→ Ziel:   $DST"

# --- Positivliste: Verzeichnisse ------------------------------------------------
# Skizzen, Prüflisten, Bilder und Hilfsskripte der einzelnen Arbeitspunkte (c47-…, c62-…) bleiben privat.
"${RSYNC[@]}" --exclude='/Design/c[0-9]*' "$SRC/Frontend/" "$DST/Frontend/"
"${RSYNC[@]}" "$SRC/FeatureScript/" "$DST/FeatureScript/"

# --- Positivliste: Einzeldateien ------------------------------------------------
mkdir -p "$DST/docs" "$DST/hardware"
cp "$SRC/API.md"                    "$DST/docs/API.md"
cp "$SRC/HARDWARE.md"               "$DST/docs/HARDWARE.md"
cp "$SRC/FIRMWARE-WORKFLOW.md"      "$DST/docs/FIRMWARE-WORKFLOW.md"
cp "$SRC/Elektrik-Architektur.drawio" "$DST/hardware/Elektrik-Architektur.drawio"
cp "$SRC/Stueckliste.csv"           "$DST/hardware/Stueckliste.csv"

# --- Bereinigung (nur in der Kopie, nie im Original) ----------------------------
# Onshape-Dokument-IDs gehören nicht in ein öffentliches Repo.
sed -i '' '/Onshape nur im Dokument/d' "$DST/docs/HARDWARE.md"

# --- Sicherheitsprüfung ---------------------------------------------------------
PATTERNS='(/Users/|iCloud|uni-freiburg|d7c95de3|218cf82f|ghp_[A-Za-z0-9]|gho_[A-Za-z0-9]|github_pat_|sk-[A-Za-z0-9]{20}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'
HITS=$(grep -rInE "$PATTERNS" \
  --exclude-dir=.git --exclude='sync-public.sh' --exclude='*.png' \
  "$DST/Frontend" "$DST/FeatureScript" "$DST/docs" "$DST/hardware" "$DST/README.md" "$DST/ROADMAP.md" 2>/dev/null || true)

if [ -n "$HITS" ]; then
  echo "✗ ABBRUCH: mögliche private Daten gefunden. Bitte prüfen, nichts committen:" >&2
  echo "$HITS" | cut -c1-200 >&2
  exit 2
fi
echo "✓ Sicherheitsprüfung bestanden (keine Secrets, Mailadressen oder privaten Pfade)."

# --- Änderungen anzeigen --------------------------------------------------------
cd "$DST"
git add -A -n >/dev/null
echo
echo "Änderungen seit dem letzten Commit:"
git status --short | head -40
echo
echo "Nächste Schritte (von Hand, nach Durchsicht):"
echo "  git add -A && git commit -m \"Update: <Was ist neu>\" && git push"
