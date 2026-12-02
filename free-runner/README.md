# Free Wine runner (personal fork)

A Wine runner built from CodeWeavers' open-source CrossOver release
(LGPL), so NotProton can run Steam games without a paid CrossOver.app.

## Build

```sh
brew install mingw-w64 bison flex autoconf automake pkgconf gettext cmake ninja
free-runner/build.sh
```

The script downloads `crossover-sources-<version>.tar.gz` from
media.codeweavers.com, checks its SHA-256, builds x86_64 freetype and
Wine from it, and installs the runner to `scratch/wine-install-x86_64`.
The first build takes a while. Later runs only rebuild what changed.

To move to a newer CrossOver source release, set `CX_VERSION` and
`CX_SHA256` at the top of `build.sh`.

## What it is

- CrossOver 26.3.0 source, Wine 11.0 base.
- x86_64 only, run under Rosetta. The source has no FEX/arm64 macOS support.
- 32-bit and 64-bit Windows games (`--enable-archs=i386,x86_64`).
- Includes CrossOver's D3DMetal glue (winemac.drv, `CX_APPLEGPTK_LIBD3DSHARED_PATH`
  in ntdll) and msync.
- Metal only: built without X11 and Vulkan.

## Wine Mono and Gecko

`build.sh` downloads Wine Mono 10.4.1 (.NET) and Wine Gecko 2.47.4 (embedded
web pages) from dl.winehq.org into `scratch/wine-addons`, checks them against
the SHA-256 hashes this Wine source pins in `dlls/appwiz.cpl/addons.c`, and
puts them in the runner's `share/wine/mono` and `share/wine/gecko`, as
CrossOver does. Without them Wine stops at prefix creation to offer a download.
About 195 MB.

## Install into NotProton

```sh
free-runner/install.sh
```

Copies the runner to
`~/Library/Application Support/notproton/runners/crossover-free-<version>`.
Then open NotProton (built from this branch) and click Install or Repair: the
app copies lsteamclient in and lists the "Free Wine <version> - Rosetta"
compatibility tool for Steam.

## Not built yet

- gnutls: needed for TLS inside Windows apps (some launchers and online features).
- gstreamer: needed for some in-game video playback.

## Disk use and time

Measured on an Apple Silicon Mac: the full build takes about 5 minutes and
`scratch/` holds about 2.7 GB (source ~1 GB, build tree ~1.1 GB, finished
runner ~655 MB). Deleting everything except `scratch/wine-install-x86_64`
afterwards leaves only the runner.

## Patches

`patches/*.patch` are applied to the Wine source once each (a stamp file in
the source tree records it).

- `0001-win32u-build-without-vulkan.patch`: CrossOver's code names
  `SONAME_LIBVULKAN` even when built `--without-vulkan`. Without it, the
  build fails. At runtime Vulkan just reports as unavailable.
- `0002-ntdll-route-steamclient-to-lsteamclient.patch`: the source version of
  `ntdll-patch/` (which binary-patches CrossOver's prebuilt ntdll). When a game
  loads Valve's `steamclient64.dll` / `steamclient.dll` (or the 32-bit
  `gameoverlayrenderer.dll`), ntdll loads `lsteamclient.dll` and points each
  matching export at it. So this runner needs no hash pins or binary patching.

## Steam bridge

The free runner uses the same bridge as the CrossOver runners: `lsteamclient`
and the `steam.exe` helper built by `make bridge` in stock Wine 11.15
(`scratch/wine`, `scratch/wine-build-dual`). CrossOver 26.3 is Wine 11.0 like
this runner and already runs on that bridge, so nothing separate is built here.
The app copies `lsteamclient` into each runner on Install or Repair.

## Graphics: D3DMetal (DX11/DX12 on Metal)

The runner is built without Vulkan and ships no Direct3D-to-Metal layer, so out of the
box games get Wine's wined3d. D3DMetal comes from your own copy of Apple's Game Porting
Toolkit, never from this repo or the runner (its license forbids passing it on):

1. Download "Evaluation environment for Windows games" from
   developer.apple.com/download/all (free Apple developer account).
2. Open the inner disk image and copy its `redist` folder to
   `~/Library/Application Support/GPTK/redist`, or set `NOTPROTON_GPTK` to where it is.
3. Copy `examples/variants/d3dmetal-gptk.conf` to
   `~/Library/Application Support/notproton/variants/`.
4. Per game, pick "D3DMetal (GPTK)" or add
   `NOTPROTON_RUNNER_VARIANT=d3dmetal %command%` to its launch options.

The launcher points `CX_APPLEGPTK_LIBD3DSHARED_PATH` (read by this source's ntdll) at the
GPTK `libd3dshared.dylib`; the variant lays GPTK's `d3d*`/`dxgi` DLLs and their links to
`libd3dshared.dylib` over a per-game copy of the runner. 64-bit games only.
`MTL_HUD_ENABLED=1` in the launch options shows Apple's Metal performance HUD.

Tested: Order of the Sinking Star (DX12-only) runs, reporting feature level 12_2.

## Graphics: DXMT (DX10/DX11 on Metal)

[DXMT](https://github.com/3Shain/dxmt) (LGPL-2.1) is the open-source alternative for
DX10/DX11, and it carries 32-bit DLLs, which GPTK lacks. Unpack a
`dxmt-<version>-builtin.tar.gz` release to `~/Library/Application Support/DXMT/<version>`
and copy `examples/variants/dxmt-free-runner.conf` to the variants folder. It shares the
"Graphics" dropdown with D3DMetal, so each game picks one of them, or
`NOTPROTON_RUNNER_VARIANT=dxmt %command%`. Checked with v0.80: the variant builds and
`winemetal.so` finds every Wine symbol it needs in this runner.

DX9 and native Vulkan/OpenGL games have no Metal path here: with neither variant they
get Wine's wined3d, which draws through OpenGL.

## Smoke test

```sh
WINEPREFIX="$PWD/scratch/test-prefix" scratch/wine-install-x86_64/bin/wine wineboot -i
WINEPREFIX="$PWD/scratch/test-prefix" scratch/wine-install-x86_64/bin/wine cmd /c ver
```

Expected: a Windows 10 prefix with system32 and syswow64, and
`Microsoft Windows 10.0.19045`. An `err:vulkan` line about
`libvulkan.1.dylib` is expected for this Metal-only build.
