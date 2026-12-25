#!/usr/bin/env bash
# Build the app and save a PNG of a window, without showing it on screen.
# Usage: scripts/app-screenshot.sh <out.png> [light|dark] [file.gp5 [--zoom <percent>] [--jump <bar>] [--rhythm under|split|numbers] [--bar-lengths quiet|ruler] [--keys "right opt+right"]]
#        scripts/app-screenshot.sh <out.png> [light|dark] --new [--keys "5"]
#        scripts/app-screenshot.sh <out.png> [light|dark] --recent <file.gp5>...
#   no file:     the Recent window (with the app's real recent list)
#   --new:       a new song's window, as File › New makes it
#   file.gp5:    that song's window; for a file that can't be opened, its error alert, plus
#                <out>-details.png with the details folded out
#   --zoom:      zoom the tab first (e.g. 150)
#   --jump:      jump to that bar first, as clicking its section does (it shows highlighted)
#   --rhythm:    draw rhythm in that style (default: the app's saved setting)
#   --bar-lengths: show bars that don't add up as "quiet" or "ruler" (default: the saved setting)
#   --keys:      then press these keys in the window (names as in plan.md §5: right, opt+left,
#                cmd+down, tab, cmd+f, return, esc, or a single character), e.g. "cmd+f 2 5"
#                With --ask they come after the answers: "esc left" shows an edit's Before.
#   --play:      as it looks while playing at this second of the song (silently); with an edit
#                shown by --ask, while that plays
#   --sections:  new sections on a new line ("newline", as without it) or running on ("flow")
#   --staff:     with the staff above the tab (without it, the tab alone)
#   --practice:  with the practice controls open (loop with --keys "cmd+l")
#   --export:    the Export as PDF box instead of the window (nothing is exported)
#   --ask:       Ask, after the questions in this file got its saved answers, for example
#                Fixtures/assistant/chat.json (nothing goes online)
#   --recent:    the Recent window listing these files instead of the real list
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
    echo "usage: scripts/app-screenshot.sh <out.png> [light|dark] [file.gp5 [--zoom N] [--jump BAR] [--rhythm STYLE] [--keys \"KEYS\"] | --recent file.gp5...]" >&2
    exit 2
}
[[ $# -ge 1 ]] || usage
out_arg=$1
shift
appearance=light
if [[ $# -ge 1 && ( $1 == light || $1 == dark ) ]]; then
    appearance=$1
    shift
fi
extra=()
if [[ $# -ge 1 && $1 == --recent ]]; then
    shift
    [[ $# -ge 1 ]] || usage
    for file in "$@"; do extra+=(--recent "$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"); done
elif [[ $# -ge 1 ]]; then
    if [[ $1 == --new ]]; then
        extra=(--new)
    else
        extra=(--open "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")")
    fi
    shift
    while [[ ${1:-} == --practice || ${1:-} == --export || ${1:-} == --staff || ( $# -ge 2 && ( $1 == --zoom || $1 == --jump || $1 == --rhythm || $1 == --sections || $1 == --bar-lengths || $1 == --keys || $1 == --play || $1 == --ask ) ) ]]; do
        if [[ $1 == --practice || $1 == --staff || $1 == --export ]]; then
            extra+=("$1")
            shift
            continue
        fi
        if [[ $1 == --ask ]]; then
            extra+=("$1" "$(cd "$(dirname "$2")" && pwd)/$(basename "$2")")
        else
            extra+=("$1" "$2")
        fi
        shift 2
    done
    [[ $# -eq 0 ]] || usage
fi

mkdir -p "$(dirname "$out_arg")"
out="$(cd "$(dirname "$out_arg")" && pwd)/$(basename "$out_arg")"
details="${out%.png}-details.png"
rm -f "$out" "$details"

scripts/build.sh
build/DerivedData/Build/Products/Debug/TabEditor.app/Contents/MacOS/TabEditor \
    --screenshot "$out" --appearance "$appearance" ${extra[@]+"${extra[@]}"} \
    2> >(grep -v remoteObjectProxy >&2)

if [[ ! -s "$out" ]]; then
    echo "error: no screenshot was written" >&2
    exit 1
fi
for file in "$out" "$details"; do
    [[ -s "$file" ]] || continue
    size=$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ {print $2}' | paste -sd x -)
    echo "Saved $file ($size px, $appearance)"
done
