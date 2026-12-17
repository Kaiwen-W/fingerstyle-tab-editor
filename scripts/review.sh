#!/usr/bin/env bash
# Snapshot review: one HTML page with every approved snapshot, and any new or changed image
# beside its approved one (plus a picture of the changed pixels, in red).
#   scripts/review.sh                  write out/review.html and print its path
#   scripts/review.sh --open           ...and open it in the browser
#   scripts/review.sh --approve NAME   make out/snapshots/NAME.png the approved snapshot
# New and changed images appear in out/snapshots/ when a snapshot test fails.
set -euo pipefail
cd "$(dirname "$0")/.."

approved_dir=Fixtures/snapshots
new_dir=out/snapshots
page=out/review.html

usage() {
    echo "usage: scripts/review.sh [--open | --approve <name>]" >&2
    exit 2
}

if [[ "${1:-}" == "--approve" ]]; then
    [[ $# -eq 2 && $2 =~ ^[A-Za-z0-9_-]+$ ]] || usage
    name=$2
    if [[ ! -f "$new_dir/$name.png" ]]; then
        echo "error: no new image named '$name' in $new_dir (run the tests first)" >&2
        exit 1
    fi
    mkdir -p "$approved_dir"
    cp "$new_dir/$name.png" "$approved_dir/$name.png"
    rm -f "$new_dir/$name.png" "$new_dir/$name-diff.png"
    echo "Approved $name: $approved_dir/$name.png"
    exit 0
fi
[[ $# -eq 0 || ( $# -eq 1 && $1 == --open ) ]] || usage

names=$(
    { ls "$approved_dir"/*.png "$new_dir"/*.png 2>/dev/null || true; } |
        xargs -n1 basename 2>/dev/null | sed 's/\.png$//' | grep -v -- '-diff$' | sort -u || true
)

mkdir -p out
{
    cat <<'HTML'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Snapshot review</title>
<style>
  body { font: 14px -apple-system, system-ui, sans-serif; margin: 24px; background: #f5f5f7; color: #1d1d1f; }
  h1 { font-size: 20px; } h2 { font-size: 16px; margin: 32px 0 8px; }
  .status { font-size: 12px; font-weight: 600; padding: 2px 8px; border-radius: 999px; margin-left: 8px; }
  .ok { background: #e3f1e6; color: #1b5e20; } .new { background: #e3ecfb; color: #0b4aa2; }
  .changed { background: #fde8e4; color: #8a1c0c; }
  .row { display: flex; gap: 16px; flex-wrap: wrap; align-items: flex-start; }
  figure { margin: 0; flex: 1 1 400px; } figcaption { font-size: 12px; color: #6e6e73; margin-bottom: 4px; }
  img { width: 100%; height: auto; border: 1px solid #d2d2d7; background: #fff; }
  code { background: #e8e8ed; padding: 1px 5px; border-radius: 4px; }
</style></head><body>
<h1>Snapshot review</h1>
<p>Approved images live in <code>Fixtures/snapshots/</code>. A new or changed one is approved with <code>scripts/review.sh --approve &lt;name&gt;</code>.</p>
HTML
    if [[ -z "$names" ]]; then
        echo "<p>No snapshots yet.</p>"
    fi
    for name in $names; do
        approved="$approved_dir/$name.png"
        new="$new_dir/$name.png"
        diff="$new_dir/$name-diff.png"
        if [[ -f "$new" && -f "$approved" ]]; then
            status='<span class="status changed">changed</span>'
        elif [[ -f "$new" ]]; then
            status='<span class="status new">new: not approved yet</span>'
        else
            status='<span class="status ok">approved</span>'
        fi
        echo "<h2>$name $status</h2><div class=\"row\">"
        [[ -f "$approved" ]] && echo "<figure><figcaption>Approved</figcaption><img src=\"../$approved\" alt=\"$name, approved\"></figure>"
        [[ -f "$new" ]] && echo "<figure><figcaption>New</figcaption><img src=\"snapshots/$name.png\" alt=\"$name, new\"></figure>"
        [[ -f "$diff" ]] && echo "<figure><figcaption>Changed pixels (red)</figcaption><img src=\"snapshots/$name-diff.png\" alt=\"$name, changed pixels\"></figure>"
        echo "</div>"
    done
    echo "</body></html>"
} >"$page"

echo "Review page: $page"
for name in $names; do
    if [[ -f "$new_dir/$name.png" ]]; then
        echo "  waiting for approval: $name (scripts/review.sh --approve $name)"
    fi
done
if [[ "${1:-}" == "--open" ]]; then
    open "$page"
fi
