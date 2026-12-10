#!/bin/bash
# Build the tweak, package it as a .deb that iOS 10's dpkg accepts, and refresh
# the Cydia repo served from docs/ (GitHub Pages).
#
# Needs: Theos ($THEOS) with the iPhoneOS10.3 SDK, ldid, macOS bsdtar, gzip, bzip2.
# Usage:  THEOS=~/theos tools/build-repo.sh
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
: "${THEOS:=$HOME/theos}"
export THEOS COPYFILE_DISABLE=1

PKG=$(awk -F': ' '/^Package:/{print $2}' control)
VER=$(awk -F': ' '/^Version:/{print $2}' control)
ARCH=$(awk -F': ' '/^Architecture:/{print $2}' control)
DEB="docs/debs/${PKG}_${VER}_${ARCH}.deb"

echo "==> compiling $PKG $VER"
make FINALPACKAGE=1 THEOS="$THEOS"
DYLIB=.theos/obj/DynamicIsland10.dylib
[ -f "$DYLIB" ] || { echo "no dylib built" >&2; exit 1; }

echo "==> staging"
STAGE=$(mktemp -d)
LIB="$STAGE/Library/MobileSubstrate/DynamicLibraries"
mkdir -p "$STAGE/DEBIAN" "$LIB"
cp "$DYLIB" DynamicIsland10.plist "$LIB/"
chmod 755 "$LIB/DynamicIsland10.dylib"; chmod 644 "$LIB/DynamicIsland10.plist"
# SHA-1 + SHA-256 code directories: what iOS 10 era tools produced
ldid -Hsha1 -Hsha256 -S "$LIB/DynamicIsland10.dylib"
cp control "$STAGE/DEBIAN/control"; chmod 644 "$STAGE/DEBIAN/control"
xattr -cr "$STAGE" 2>/dev/null || true

echo "==> packing (plain ustar, root:wheel; old dpkg rejects pax headers)"
TMP=$(mktemp -d)
TARF=(--format ustar --no-xattrs --no-acls --no-fflags --no-mac-metadata --uid 0 --gid 0 --uname root --gname wheel)
printf '2.0\n' > "$TMP/debian-binary"
tar -C "$STAGE/DEBIAN" "${TARF[@]}" -czf "$TMP/control.tar.gz" .
tar -C "$STAGE" "${TARF[@]}" --exclude ./DEBIAN -czf "$TMP/data.tar.gz" .
mkdir -p docs/debs
rm -f "$DEB"
( cd "$TMP" && ar -rc "$ROOT/$DEB" debian-binary control.tar.gz data.tar.gz )
rm -rf "$STAGE" "$TMP"

echo "==> repo index"
cd docs
: > Packages
for f in debs/*.deb; do
  T=$(mktemp -d)
  ( cd "$T" && ar x "$OLDPWD/$f" control.tar.gz && tar xzf control.tar.gz ./control )
  sed '/^[[:space:]]*$/d' "$T/control" >> Packages
  {
    echo "Filename: ./$f"
    echo "Size: $(stat -f%z "$f")"
    echo "MD5sum: $(md5 -q "$f")"
    echo "SHA1: $(shasum -a1 "$f" | cut -d' ' -f1)"
    echo "SHA256: $(shasum -a256 "$f" | cut -d' ' -f1)"
    echo
  } >> Packages
  rm -rf "$T"
done
gzip -9 -n -c Packages > Packages.gz
bzip2 -9 -c Packages > Packages.bz2
echo "==> done: $DEB"
