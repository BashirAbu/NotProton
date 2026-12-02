#!/bin/sh
# Copies the runner free-runner/build.sh made into NotProton's runners folder, where
# the app and compat_run.sh find it as build free-<CrossOver source version>.
#
#   free-runner/install.sh          then open NotProton and click Install (or Repair)
#
# The app then copies lsteamclient into the runner and lists the
# "Free Wine <version> - Rosetta" compatibility tool for Steam.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
install="${FREE_RUNNER:-$repo/scratch/wine-install-x86_64}"
runners="$HOME/Library/Application Support/notproton/runners"

[ -x "$install/lib/wine/x86_64-unix/wine" ] && [ -x "$install/bin/wineserver" ] || {
    echo "==> no runner at $install, run free-runner/build.sh first" >&2
    exit 1
}
version="$(cat "$install/share/notproton-free-version" 2>/dev/null || true)"
case "$version" in
    "" | .* | *. | *[!0-9.]*) echo "==> $install has no valid share/notproton-free-version" >&2; exit 1 ;;
esac

build="free-$version"
target="$runners/crossover-$build"
if [ -d "$target" ] && pgrep -f "$target/" >/dev/null 2>&1; then
    echo "==> a game or Wine tool is running from $target, quit it first" >&2
    exit 1
fi

mkdir -p "$runners"
staging="$runners/.crossover-$build.new"
rm -rf "$staging"
mkdir -p "$staging"
# APFS clone where possible, plain copy otherwise.
cp -c -R "$install" "$staging/CrossOver" 2>/dev/null || cp -R "$install" "$staging/CrossOver"
# Headers and build tools are only needed to build against Wine.
rm -rf "$staging/CrossOver/include"
rm -rf "$target"
mv "$staging" "$target"
/usr/bin/tmutil addexclusion "$target" >/dev/null 2>&1 || true

echo "==> installed build $build at $target"
echo "    Open NotProton and click Install (or Repair) to finish setting it up."
