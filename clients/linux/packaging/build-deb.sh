#!/usr/bin/env bash
# Build Freefall-linux-amd64.deb for Ubuntu/Kubuntu 24.04 and 26.04 (amd64):
# the same bundled client + brain as the AppImage, in a proper /usr layout.
# Builds only; never uploads or publishes.
#
#   clients/linux/packaging/build-deb.sh [--rebuild]
#
# Reuses .scratch/appimage/Freefall.AppDir when it exists (build the
# AppImage first, or pass --rebuild); otherwise builds it, which needs
# cargo, libpipewire-0.3-dev, clang, curl, sha256sum, tar, file.
# Build on Ubuntu 24.04 so the glibc floor stays at 24.04; the package
# names below exist on both 24.04 (noble) and 26.04 (resolute).
#
# Output: .scratch/deb/Freefall-linux-amd64.deb
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
APPDIR="$ROOT/.scratch/appimage/Freefall.AppDir"
OUT="$ROOT/.scratch/deb"
STAGE="$OUT/root"
DEB="$OUT/Freefall-linux-amd64.deb"

if [ "$(uname -s)-$(uname -m)" != "Linux-x86_64" ]; then
  echo "build-deb.sh runs on Linux x86_64 only" >&2
  exit 2
fi
command -v dpkg-deb >/dev/null || { echo "dpkg-deb not found (apt install dpkg-dev)" >&2; exit 2; }

if [ "${1:-}" = "--rebuild" ] || [ ! -x "$APPDIR/usr/bin/freefall-linux" ] || [ ! -x "$APPDIR/python/bin/python3" ]; then
  bash "$ROOT/clients/linux/packaging/build-appimage.sh"
fi

VERSION=$(sed -n 's/^version = "\([^"]*\)"/\1/p' "$ROOT/pyproject.toml" | head -1)
[ -n "$VERSION" ] || { echo "no version in pyproject.toml" >&2; exit 1; }
# Never package a stale AppDir: its brain must be this version.
APPDIR_VERSION=$("$APPDIR/python/bin/python3" -I -c 'import freefall; print(freefall.__version__)' 2>/dev/null || echo none)
if [ "$APPDIR_VERSION" != "$VERSION" ]; then
  echo "AppDir brain is $APPDIR_VERSION, want $VERSION: rebuilding" >&2
  bash "$ROOT/clients/linux/packaging/build-appimage.sh"
fi

echo "packaging freefall $VERSION (amd64)"
rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN" "$STAGE/usr/bin" "$STAGE/usr/lib/freefall" \
  "$STAGE/usr/share/applications" \
  "$STAGE/usr/share/icons/hicolor/scalable/apps" \
  "$STAGE/usr/share/doc/freefall"

# The bundled tree, exactly as the AppImage runs it: AppRun finds
# python/ and usr/bin/freefall-linux next to itself.
install -m 0755 "$APPDIR/AppRun" "$STAGE/usr/lib/freefall/AppRun"
cp -a --no-preserve=ownership "$APPDIR/usr" "$APPDIR/python" "$STAGE/usr/lib/freefall/"
find "$STAGE/usr/lib/freefall" -name '__pycache__' -type d -prune -exec rm -rf {} +

cat > "$STAGE/usr/bin/freefall" <<'EOF'
#!/bin/sh
exec /usr/lib/freefall/AppRun "$@"
EOF
chmod 0755 "$STAGE/usr/bin/freefall"

# The desktop file basename is the portal app id (ai.freefall.app), which
# the GlobalShortcuts portal registration requires to be installed.
install -m 0644 "$ROOT/clients/linux/packaging/ai.freefall.app.desktop" \
  "$STAGE/usr/share/applications/ai.freefall.app.desktop"
install -m 0644 "$ROOT/clients/linux/packaging/freefall.svg" \
  "$STAGE/usr/share/icons/hicolor/scalable/apps/ai.freefall.app.svg"

cat > "$STAGE/usr/share/doc/freefall/copyright" <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: Freefall
Source: https://github.com/papabrosio/freefall
Upstream-Contact: https://github.com/walidboulanouar/freefall

Files: *
Copyright: 2026 Freefall contributors
License: MIT
 Permission is hereby granted, free of charge, to any person obtaining a
 copy of this software and associated documentation files (the
 "Software"), to deal in the Software without restriction, including
 without limitation the rights to use, copy, modify, merge, publish,
 distribute, sublicense, and/or sell copies of the Software, and to
 permit persons to whom the Software is furnished to do so, subject to
 the following conditions:
 .
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 .
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
 CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
 TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
 SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
EOF
gzip -9cn "$ROOT/docs/release-notes/v$VERSION.md" > "$STAGE/usr/share/doc/freefall/changelog.gz" 2>/dev/null \
  || echo "freefall ($VERSION) unstable; urgency=medium" | gzip -9cn > "$STAGE/usr/share/doc/freefall/changelog.gz"

INSTALLED_KB=$(du -sk "$STAGE/usr" | cut -f1)
# Recommends is only the GTK portal backend: stock Kubuntu already ships
# xdg-desktop-portal-kde, and recommending it would make apt pull the
# Plasma stack onto GNOME machines (and CI runners) that lack any backend.
cat > "$STAGE/DEBIAN/control" <<EOF
Package: freefall
Version: $VERSION
Section: utils
Priority: optional
Architecture: amd64
Maintainer: papabrosio <papabrosio@users.noreply.github.com>
Installed-Size: $INSTALLED_KB
Depends: libc6 (>= 2.39), libpipewire-0.3-0t64 | libpipewire-0.3-0, dbus-user-session | dbus, xdg-desktop-portal, pipewire, wireplumber, at-spi2-core, ca-certificates
Recommends: xdg-desktop-portal-gtk
Homepage: https://github.com/papabrosio/freefall
Description: Computer-use agent for Kubuntu/Ubuntu (KDE Plasma Wayland first)
 Freefall sees your screen and acts on it when you ask, by text, with the
 model you choose. It shows what it is about to do and asks before
 anything that sends, deletes or pays. Dry-run is the default.
 .
 Primary target: Kubuntu 26.04 LTS, KDE Plasma on Wayland (ScreenCast
 portal picker, PipeWire frames, AT-SPI, Super+Esc stop shortcut).
 Ubuntu/Kubuntu 24.04 and X11 sessions also work. The brain and its
 Python are bundled; API keys come from environment variables.
EOF

# md5sums for everything except DEBIAN itself.
(cd "$STAGE" && find usr -type f -exec md5sum {} + > DEBIAN/md5sums)

# Normalize directory modes (some build filesystems create 2770 dirs,
# which dpkg-deb rejects for DEBIAN).
find "$STAGE" -type d -exec chmod 0755 {} +
mkdir -p "$OUT"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB" >/dev/null
sha256sum "$DEB"
echo "built $DEB (not published)"
