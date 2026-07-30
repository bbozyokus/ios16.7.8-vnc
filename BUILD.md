# Building TrollVNC from source

The complete TrollVNC source ships as `source.tar.gz`, so the included `.deb`
can be rebuilt, and to satisfy the GPLv2 source-availability requirement.

```bash
tar xzf source.tar.gz     # unpacks into ./source
```

You do **not** need this to use `install.sh` — the installer only looks for the
`com.82flex.trollvnc_*.deb` sitting next to it.

- Upstream: <https://github.com/OwnGoalStudio/TrollVNC>
- Version in the archive: **3.2-272**
- License: **GPLv2** (see `source/COPYING`)

Build artefacts (`.theos/`, `packages/`) and the `.git` directory were removed;
everything needed to compile is present, including the prebuilt arm64 static
libraries under `source/lib/` (libvncserver, OpenSSL, libjpeg-turbo, libpng,
SASL, LZO).

## Requirements

| What | Version used | Notes |
|---|---|---|
| macOS | 12.7.6 | Any version that runs the Xcode below |
| Xcode | 14.2 | Provides the compiler and the base toolchain |
| Theos | current `main` | Build system, <https://github.com/theos/theos> |
| Theos SDK | `iPhoneOS16.5.sdk` | **Required** — see the note below |
| ldid | 2.1.5 | Code signing, `brew install ldid` |

### Why a Theos SDK instead of Xcode's

Xcode's iOS SDK does **not** ship stubs for private frameworks. Linking fails
with:

```
ld: framework not found FrontBoardServices
```

TrollVNC links against the private `FrontBoardServices` and `Preferences`
frameworks, whose `.tbd` stubs only exist in the Theos SDK set. Installing
`iPhoneOS16.5.sdk` fixes it. The repo carries stubs for a few private
frameworks under `PrivateFrameworks/`, but the Makefile only puts them on the
search path for **simulator** builds.

## Setup

```bash
# 1. Theos
git clone --recursive https://github.com/theos/theos.git ~/theos
export THEOS=~/theos

# 2. Only the SDK that is actually needed (~259 MB instead of the full set)
cd "$THEOS"
rm -rf sdks
git clone --filter=blob:none --sparse --depth 1 https://github.com/theos/sdks.git sdks
cd sdks && git sparse-checkout set iPhoneOS16.5.sdk

# 3. Signing tool
brew install ldid
```

> Do **not** run `git sparse-checkout` inside `$THEOS` itself — if the `sdks`
> submodule directory is empty, git applies the command to the parent Theos
> repository and strips its working tree. Recover with
> `git -C "$THEOS" sparse-checkout disable`.

## Build

```bash
tar xzf source.tar.gz
export THEOS=~/theos
cd source
make package FINALPACKAGE=1
```

The package lands in `packages/com.82flex.trollvnc_3.2-272_iphoneos-arm.deb`.
Copy it next to `install.sh` to ship it — the installer
picks up whatever `com.82flex.trollvnc_*.deb` it finds there.

### Build targets

The Makefile defaults to `TARGET := iphone:clang:16.5:14.0` (SDK 16.5,
deployment target iOS 14.0) and `ARCHS := arm64`. Overriding the SDK on the
command line works if you have a different one:

```bash
make package FINALPACKAGE=1 TARGET=iphone:clang:16.2:14.0
```

…but note that an Xcode SDK will fail at link time for the reason above.

### Package scheme

With `THEOS_PACKAGE_SCHEME` unset the build produces a **rootful**
(`iphoneos-arm`) package, which is what palera1n rootful devices need. For a
rootless jailbreak build with:

```bash
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

## What the package contains

```
/usr/bin/trollvncserver                          the VNC daemon
/Library/LaunchDaemons/com.82flex.trollvnc.plist  starts it at boot (KeepAlive)
/usr/share/trollvnc/webclients/                   bundled noVNC browser client
/Library/PreferenceBundles/TrollVNCPrefs.bundle   Settings pane (needs preferenceloader)
/Library/ControlCenter/Bundles/CCTrollVNC.bundle  Control Center toggle (needs injection)
```

`trollvncserver` is a standalone daemon — it does **not** need MobileSubstrate
or ElleKit. Only the Settings pane and the Control Center toggle do, which is
why the package declares a `preferenceloader` dependency that `install.sh`
bypasses with `--force-depends`.
