#!/usr/bin/env bash
# Check a built Freefall .deb: metadata, contents, and that the extracted
# launcher answers --help and runs the offline demo.
#
#   clients/linux/packaging/check-deb.sh [path-to.deb]
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
DEB="${1:-$ROOT/.scratch/deb/Freefall-linux-amd64.deb}"
[ -f "$DEB" ] || { echo "no such .deb: $DEB" >&2; exit 2; }

echo "== metadata"
dpkg-deb --info "$DEB"
for field in "Package: freefall" "Architecture: amd64" "xdg-desktop-portal" "at-spi2-core" "pipewire"; do
  dpkg-deb --field "$DEB" Package Architecture Depends Recommends | grep -qF "$field" \
    || { echo "control is missing: $field" >&2; exit 1; }
done

echo "== contents"
CONTENTS=$(dpkg-deb --contents "$DEB")
echo "$CONTENTS" | grep -E 'usr/bin/freefall$|ai\.freefall\.app\.desktop|ai\.freefall\.app\.svg|usr/lib/freefall/AppRun|freefall-linux$' 
for path in ./usr/bin/freefall ./usr/lib/freefall/AppRun \
  ./usr/share/applications/ai.freefall.app.desktop \
  ./usr/share/icons/hicolor/scalable/apps/ai.freefall.app.svg; do
  case "$CONTENTS" in
    *" $path"*) ;;
    *) echo ".deb is missing $path" >&2; exit 1 ;;
  esac
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
dpkg-deb --extract "$DEB" "$TMP"
grep -qx 'exec /usr/lib/freefall/AppRun "$@"' "$TMP/usr/bin/freefall"

echo "== extracted --help and --version"
"$TMP/usr/lib/freefall/AppRun" --help | head -3
"$TMP/usr/lib/freefall/AppRun" client --version

echo "== extracted offline demo (scripted model, fake screen, no key)"
"$TMP/usr/lib/freefall/AppRun" demo

echo "check-deb: ok"
