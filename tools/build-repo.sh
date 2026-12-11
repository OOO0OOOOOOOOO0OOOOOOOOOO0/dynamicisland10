#!/bin/bash
# Build every tweak, package each as a .deb that iOS 10's dpkg accepts, and refresh
# the Cydia repo served from docs/ (GitHub Pages).
#
# Needs: Theos ($THEOS) with the iPhoneOS10.3 SDK, ldid, macOS bsdtar, gzip, bzip2.
# Usage:  THEOS=~/theos tools/build-repo.sh
set -euo pipefail
[ "${META_ONLY:-}" = 1 ] && SKIP_TWEAKS=1 || SKIP_TWEAKS=0
cd "$(dirname "$0")/.."
ROOT="$PWD"
: "${THEOS:=$HOME/theos}"
export THEOS COPYFILE_DISABLE=1

TARF=(--format ustar --no-xattrs --no-acls --no-fflags --no-mac-metadata --uid 0 --gid 0 --uname root --gname wheel)
mkdir -p docs/debs

build_one() {   # $1 = project dir (Makefile + Tweak.x + control + <TWEAK_NAME>.plist)
  local dir="$1"
  ( cd "$dir"
    local name pkg ver arch
    name=$(awk -F'= *' '/^TWEAK_NAME/{print $2}' Makefile | tr -d ' ')
    pkg=$(awk -F': ' '/^Package:/{print $2}' control)
    ver=$(awk -F': ' '/^Version:/{print $2}' control)
    arch=$(awk -F': ' '/^Architecture:/{print $2}' control)
    local deb="$ROOT/docs/debs/${pkg}_${ver}_${arch}.deb"
    echo "==> compiling $pkg $ver ($dir)"
    make FINALPACKAGE=1 THEOS="$THEOS"
    local dylib=".theos/obj/$name.dylib"
    [ -f "$dylib" ] || { echo "no dylib built for $name" >&2; exit 1; }
    if nm -u "$dylib" | grep -qE "objc_alloc|objc_opt_"; then echo "$name imports iOS 13+ runtime calls" >&2; exit 1; fi
    local stage tmp lib
    stage=$(mktemp -d); tmp=$(mktemp -d)
    lib="$stage/Library/MobileSubstrate/DynamicLibraries"
    mkdir -p "$stage/DEBIAN" "$lib"
    cp "$dylib" "$name.plist" "$lib/"
    chmod 755 "$lib/$name.dylib"; chmod 644 "$lib/$name.plist"
    # SHA-1 + SHA-256 code directories: what iOS 10 era tools produced
    ldid -Hsha1 -Hsha256 -S "$lib/$name.dylib"
    cp control "$stage/DEBIAN/control"; chmod 644 "$stage/DEBIAN/control"
    xattr -cr "$stage" 2>/dev/null || true
    # plain ustar, root:wheel: old dpkg rejects pax / xattr headers
    printf '2.0\n' > "$tmp/debian-binary"
    tar -C "$stage/DEBIAN" "${TARF[@]}" -czf "$tmp/control.tar.gz" .
    tar -C "$stage" "${TARF[@]}" --exclude ./DEBIAN -czf "$tmp/data.tar.gz" .
    rm -f "$deb"
    ( cd "$tmp" && ar -rc "$deb" debian-binary control.tar.gz data.tar.gz )
    rm -rf "$stage" "$tmp"
    echo "==> built $(basename "$deb")"
  )
}

build_meta() {  # $1 = folder with only a control file: a package that installs the others
  local dir="$1" pkg ver arch stage tmp deb
  pkg=$(awk -F': ' '/^Package:/{print $2}' "$dir/control")
  ver=$(awk -F': ' '/^Version:/{print $2}' "$dir/control")
  arch=$(awk -F': ' '/^Architecture:/{print $2}' "$dir/control")
  deb="$ROOT/docs/debs/${pkg}_${ver}_${arch}.deb"
  stage=$(mktemp -d); tmp=$(mktemp -d)
  mkdir -p "$stage/DEBIAN"; cp "$dir/control" "$stage/DEBIAN/control"; chmod 644 "$stage/DEBIAN/control"
  printf '2.0\n' > "$tmp/debian-binary"
  tar -C "$stage/DEBIAN" "${TARF[@]}" -czf "$tmp/control.tar.gz" .
  tar -C "$stage" "${TARF[@]}" --exclude ./DEBIAN -czf "$tmp/data.tar.gz" .
  rm -f "$deb"; ( cd "$tmp" && ar -rc "$deb" debian-binary control.tar.gz data.tar.gz )
  rm -rf "$stage" "$tmp"; echo "==> built $(basename "$deb")"
}

# root project (Dynamic Island) + every sub-project that has a control file
[ $SKIP_TWEAKS = 1 ] || build_one .
[ $SKIP_TWEAKS = 1 ] || for d in */; do [ -f "$d/control" ] && [ -f "$d/Makefile" ] && build_one "${d%/}"; done
for d in */; do [ -f "$d/control" ] && [ ! -f "$d/Makefile" ] && build_meta "${d%/}"; done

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
echo "==> done: $(ls debs | wc -l | tr -d " ") packages indexed"
