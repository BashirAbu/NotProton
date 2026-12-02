#!/bin/sh
# Builds a free x86_64 (Rosetta) Wine runner from CodeWeavers' published
# CrossOver source, so NotProton can run without a CrossOver.app install.
#
#   free-runner/build.sh            runs every step, skipping ones already done
#
# Everything lands under scratch/ in the repo:
#   scratch/cx-src/                 downloaded and unpacked CrossOver source
#   scratch/cx-deps-x86_64/         x86_64 freetype built from that source
#   scratch/build-wine-x86_64/      Wine build tree
#   scratch/wine-install-x86_64/    the finished runner (make install)
#
# Needs: Homebrew, Rosetta, Xcode command line tools, and
#   brew install mingw-w64 bison flex autoconf automake pkgconf gettext cmake ninja
set -eu

CX_VERSION="${CX_VERSION:-26.3.0}"
CX_SHA256="${CX_SHA256:-ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872}"
CX_URL="https://media.codeweavers.com/pub/crossover/source/crossover-sources-$CX_VERSION.tar.gz"

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
scratch="$repo/scratch"
src="$scratch/cx-src"
deps="$scratch/cx-deps-x86_64"
build="$scratch/build-wine-x86_64"
install="$scratch/wine-install-x86_64"

# The bison and flex macOS ships are too old for Wine.
PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/flex/bin:/opt/homebrew/bin:$PATH"
export PATH

missing=""
for tool in curl cmake ninja bison flex x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc; do
    command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
    echo "==> missing tools:$missing" >&2
    echo "    brew install mingw-w64 bison flex autoconf automake pkgconf gettext cmake ninja" >&2
    exit 1
fi
arch -x86_64 /usr/bin/true 2>/dev/null || { echo "==> Rosetta is not installed" >&2; exit 1; }

# 1. Source
tarball="$src/crossover-sources-$CX_VERSION.tar.gz"
if [ ! -d "$src/sources/wine" ]; then
    mkdir -p "$src"
    [ -f "$tarball" ] || curl -fL -o "$tarball" "$CX_URL"
    got="$(shasum -a 256 "$tarball" | cut -d' ' -f1)"
    [ "$got" = "$CX_SHA256" ] || { echo "==> $tarball is $got, expected $CX_SHA256" >&2; exit 1; }
    tar -xzf "$tarball" -C "$src"
fi
echo "==> CrossOver $CX_VERSION source: $(cat "$src/sources/wine/VERSION")"

# Our patches to the Wine source, applied once each.
for p in "$here"/patches/*.patch; do
    [ -f "$p" ] || continue
    stamp="$src/sources/wine/.np-applied-$(basename "$p")"
    [ -f "$stamp" ] && continue
    patch -d "$src/sources/wine" -p1 -N < "$p"
    touch "$stamp"
done

# 2. freetype (Wine loads it at runtime for font rendering)
if [ ! -f "$deps/lib/libfreetype.6.dylib" ]; then
    # The tarball leaves out freetype's optional dlg debug-logging submodule.
    ft="$src/sources/freetype"
    mkdir -p "$ft/include/dlg" "$ft/src/dlg"
    touch "$ft/include/dlg/output.h" "$ft/include/dlg/dlg.h" "$ft/src/dlg/dlg.c"
    cmake -S "$ft" -B "$scratch/build-freetype-x86_64" -G Ninja \
        -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$deps" -DBUILD_SHARED_LIBS=ON \
        -DCMAKE_INSTALL_NAME_DIR="$deps/lib" \
        -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_PNG=ON \
        -DFT_DISABLE_BZIP2=ON -DFT_REQUIRE_ZLIB=ON
    cmake --build "$scratch/build-freetype-x86_64"
    cmake --install "$scratch/build-freetype-x86_64"
fi

# 3. Wine. Metal only: no X11, no Vulkan. Linux-only and printing/scanning
# features are left out. gnutls and gstreamer are not built yet.
mkdir -p "$build"
if [ ! -f "$build/Makefile" ]; then
    (cd "$build" && arch -x86_64 /bin/sh "$src/sources/wine/configure" \
        --prefix="$install" --host=x86_64-apple-darwin \
        --enable-archs=i386,x86_64 --disable-tests --without-x --without-vulkan \
        --without-gstreamer --without-gnutls --without-sdl --without-cups --without-sane \
        --without-gphoto --without-krb5 --without-netapi --without-pcap --without-usb \
        --without-v4l2 --without-dbus \
        CC="clang -arch x86_64" CXX="clang++ -arch x86_64" OBJC="clang -arch x86_64" \
        CFLAGS="-O2 -mmacosx-version-min=11.0" OBJCFLAGS="-O2 -mmacosx-version-min=11.0" \
        CROSSCFLAGS="-O2" \
        FREETYPE_CFLAGS="-I$deps/include/freetype2" FREETYPE_LIBS="-L$deps/lib -lfreetype")
fi
(cd "$build" && arch -x86_64 make -j"$(sysctl -n hw.ncpu)")
(cd "$build" && arch -x86_64 make install)

# Wine dlopens freetype by name, so it has to sit next to the unix libraries.
cp -f "$deps/lib/libfreetype.6.dylib" "$install/lib/wine/x86_64-unix/"

# NotProton's patcher extends the loader's existing entitlements with the dyld one
# (DYLD_INSERT_LIBRARIES carries the Steam overlay). The linker's ad-hoc signature has
# none, so sign it with what Wine needs plus that one. No hardened runtime, so these
# only document intent; an x86_64 binary without it allows all of this anyway.
entitlements="$scratch/wine-entitlements.plist"
cat > "$entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.cs.allow-jit</key><true/>
    <key>com.apple.security.cs.allow-unsigned-executable-memory</key><true/>
    <key>com.apple.security.cs.disable-executable-page-protection</key><true/>
    <key>com.apple.security.cs.disable-library-validation</key><true/>
    <key>com.apple.security.cs.allow-dyld-environment-variables</key><true/>
</dict>
</plist>
PLIST
codesign -f -s - --entitlements "$entitlements" "$install/lib/wine/x86_64-unix/wine"

# Wine Mono (.NET) and Wine Gecko (embedded web pages). CrossOver ships them in the app;
# without them Wine stops at prefix creation to offer a download. Versions and hashes
# are the ones this Wine source pins in dlls/appwiz.cpl/addons.c.
addons="$scratch/wine-addons"
mkdir -p "$addons"
fetch_addon() { # <url dir> <file> <sha256> <runner subdir>
    [ -f "$addons/$2" ] || curl -fL -o "$addons/$2" "$1/$2"
    got="$(shasum -a 256 "$addons/$2" | cut -d' ' -f1)"
    if [ "$got" != "$3" ]; then
        rm -f "$addons/$2"
        echo "==> $2 is $got, expected $3" >&2
        exit 1
    fi
    mkdir -p "$install/share/wine/$4"
    cp -f "$addons/$2" "$install/share/wine/$4/"
}
fetch_addon https://dl.winehq.org/wine/wine-mono/10.4.1 wine-mono-10.4.1-x86.msi \
    071f4b2887e1c97a11d791ff3d65be9429eed6dec4c2708888bfd546ba358e23 mono
fetch_addon https://dl.winehq.org/wine/wine-gecko/2.47.4 wine-gecko-2.47.4-x86.msi \
    26cecc47706b091908f7f814bddb074c61beb8063318e9efc5a7f789857793d6 gecko
fetch_addon https://dl.winehq.org/wine/wine-gecko/2.47.4 wine-gecko-2.47.4-x86_64.msi \
    e590b7d988a32d6aa4cf1d8aa3aa3d33766fdd4cf4c89c2dcc2095ecb28d066f gecko

printf '%s\n' "$CX_VERSION" > "$install/share/notproton-free-version"

echo "==> runner installed at $install"
