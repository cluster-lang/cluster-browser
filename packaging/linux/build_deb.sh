#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PKG="$ROOT/dist/cluster-browser_1.0.0_amd64"
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/usr/local/bin" "$PKG/usr/share/applications" "$PKG/usr/share/icons/hicolor/512x512/apps" "$PKG/usr/share/icons/hicolor/192x192/apps"

cp "$ROOT/bin/cluster-browser" "$PKG/usr/local/bin/cluster-browser"
chmod 0755 "$PKG/usr/local/bin/cluster-browser"
cp "$ROOT/packaging/linux/cluster-browser.desktop" "$PKG/usr/share/applications/cluster-browser.desktop"
cp "$ROOT/assets/logo/web/icon-512.png" "$PKG/usr/share/icons/hicolor/512x512/apps/cluster-browser.png"
cp "$ROOT/assets/logo/web/icon-192.png" "$PKG/usr/share/icons/hicolor/192x192/apps/cluster-browser.png"

cat > "$PKG/DEBIAN/control" << 'EOF'
Package: cluster-browser
Version: 1.0.0
Section: web
Priority: optional
Architecture: amd64
Maintainer: Mohammad Zaid <zk-mohammad@proton.me>
Description: Zero-dependency lightweight browser and built-in MCP AI server in pure Cluster
EOF

if command -v dpkg-deb >/dev/null 2>&1; then
  dpkg-deb --build "$PKG" "$ROOT/dist/cluster-browser_1.0.0_amd64.deb"
  ls -lh "$ROOT/dist/cluster-browser_1.0.0_amd64.deb"
fi
