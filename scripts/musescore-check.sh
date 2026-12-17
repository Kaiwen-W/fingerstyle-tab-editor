#!/usr/bin/env bash
# Ask MuseScore to open a GP5 file and convert it to MusicXML + PDF in out/musescore/.
# Fails if MuseScore can't convert it; otherwise prints what MuseScore saw.
# Usage: scripts/musescore-check.sh <file.gp5>      (set MSCORE=... to use another MuseScore)
set -euo pipefail
cd "$(dirname "$0")/.."

mscore="${MSCORE:-/Applications/MuseScore 4.app/Contents/MacOS/mscore}"
if [[ $# -ne 1 ]]; then
    echo "usage: scripts/musescore-check.sh <file.gp5>" >&2
    exit 2
fi
if [[ ! -x "$mscore" ]]; then
    echo "error: MuseScore not found at $mscore (set MSCORE=...)" >&2
    exit 1
fi

name="$(basename "$(dirname "$1")")-$(basename "${1%.*}")" # folder prefix keeps copies apart
outdir=out/musescore
xml="$outdir/$name.musicxml"
pdf="$outdir/$name.pdf"
log="$outdir/$name.log"
mkdir -p "$outdir"
rm -f "$xml" "$pdf"

if ! "$mscore" -o "$xml" "$1" >"$log" 2>&1 || [[ ! -s "$xml" ]]; then
    echo "MuseScore could NOT convert $1. Log: $log" >&2
    exit 1
fi
"$mscore" -o "$pdf" "$1" >>"$log" 2>&1 || true # the PDF is only for looking at

count() { grep -cE "$1" "$xml" || true; }
echo "MuseScore opened $1"
echo "  notes+rests $(count '<note[ >]')  lyrics $(count '<lyric[ >]')  text $(count '<words[ >]')  chord names $(count '<harmony[ >]')  markers $(count '<rehearsal[ >]')"
echo "  MusicXML: $xml"
if [[ -s "$pdf" ]]; then echo "  PDF:      $pdf"; fi
