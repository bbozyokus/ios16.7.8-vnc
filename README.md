# vnc-release — one-shot VNC setup for a jailbroken iPhone

Installs a **TrollVNC** server on a jailbroken iPhone from your Mac, configures
it, starts it and verifies over the network that it actually works. Wipe and
re-jailbreak the phone, run the script again, done.

```
├── install.sh                                    run this from your Mac
├── com.82flex.trollvnc_3.2-272_iphoneos-arm.deb  prebuilt package (rootful)
├── usage.md                                      this file
├── BUILD.md                                      how to rebuild the package
└── source.tar.gz                                 complete source (GPLv2)
```

`install.sh` only needs the `.deb` next to it — `source.tar.gz` is there for
rebuilding and for GPL source availability, not for installing.

## Tested on

| | |
|---|---|
| **Device** | iPhone 8 (`iPhone10,4`), A11 |
| **iOS** | 16.7.8 (build `20H343`) |
| **Jailbreak** | palera1n, **rootful** |
| **TrollVNC** | 3.2-272 (built from `source/`) |
| **Host** | macOS 12.7.6, Xcode 14.2 |
| **Date** | 2026-07-31 |

Should work on any rootful jailbreak running iOS 14 or newer — that is the
deployment target the package is built with — but the table above is what was
actually verified end to end.

## Requirements

**On the Mac**

- `sshpass` **or** `expect` — `expect` ships with macOS, so this is usually
  already satisfied:
  ```bash
  brew install sshpass
  ```
- `python3` (optional) — used for the thorough verification step; without it the
  script falls back to `nc` and only checks the RFB banner.

**On the iPhone**

- Jailbreak (palera1n **rootful**, iOS 14+)
- SSH reachable — `openssh` installed, phone on the same network as the Mac
- `dpkg` (part of the Procursus bootstrap)

## Usage

Interactive — asks for everything:

```bash
./install.sh
```

It prompts for: IP address, SSH username (default `mobile`), SSH password, VNC
password (leave empty and it generates a random one) and whether to install the
optional UI packages.

Fully non-interactive:

```bash
./install.sh --ip 192.168.1.100 --user mobile --pass '<ssh-password>' \
             --vnc-pass '<vnc-password>' --name iPhone8 --no-ui
```

### Options

| Option | Description |
|---|---|
| `--ip ADDRESS` | iPhone IP address |
| `--user USERNAME` | SSH username (default `mobile`) |
| `--pass PASSWORD` | SSH password (prompted silently if omitted) |
| `--vnc-pass PASS` | VNC password (prompted; random if left empty) |
| `--vnc-port PORT` | VNC port (default `5901`) |
| `--name NAME` | Desktop name shown to VNC clients |
| `--with-ui` | Also install `ellekit` + `preferenceloader` |
| `--no-ui` | Skip the UI packages without asking |

> Classic VNC authentication only uses the **first 8 characters** of the
> password. The script warns if you supply a longer one.

## What it does

1. Checks for the `.deb` and a password transport (`sshpass` / `expect`)
2. Connects over SSH and detects whether the account is root (otherwise `sudo`)
3. Copies the package and a small installer script to `/tmp` on the device
4. Installs with `dpkg -i --force-depends`
5. Writes `/var/mobile/Library/Preferences/com.82flex.trollvnc.plist` with the
   password, mode `600`, owned by `mobile`
6. Starts the daemon via `launchctl`
7. **Verifies from the Mac**: performs the RFB handshake and confirms the server
   really requires a password
8. Prints the result and the connection details

Exit code `0` on success, `1` on failure. The script is idempotent — running it
again reinstalls, rewrites the settings and restarts the daemon.

## Connecting

```bash
open vnc://192.168.1.100:5901
```

That opens the built-in macOS Screen Sharing app, which asks for the VNC
password. Alternatively: Finder → Go → Connect to Server.

The daemon is registered as a LaunchDaemon with `KeepAlive`, so it comes back on
its own after a reboot.

## After installation

**Change the password** — easiest is to re-run the script with a new
`--vnc-pass`. Manually: edit `FullPassword` in
`/var/mobile/Library/Preferences/com.82flex.trollvnc.plist`, then

```bash
sudo launchctl kickstart -k system/com.82flex.trollvnc
```

**Uninstall**

```bash
sudo dpkg -P com.82flex.trollvnc
```

**Browser access** — the noVNC client ships inside the package. Add these keys
to the settings plist and restart the daemon to reach it at `http://<ip>:5801`:

```xml
<key>HttpPort</key>
<integer>5801</integer>
<key>HttpDir</key>
<string>/usr/share/trollvnc/webclients</string>
```

The full list of supported settings keys is in `source/README.md` inside the archive.

## Known behaviour

**No "Settings > TrollVNC" pane.** The package depends on `preferenceloader`;
when that is missing the script continues with `--force-depends`. The VNC server
is unaffected — it is a standalone daemon and does not need MobileSubstrate or
ElleKit. Only the Settings pane and the Control Center toggle do. Run with
`--with-ui` to install `ellekit` + `preferenceloader`, then respring
(`sudo sbreload`).

**dpkg dependency warning during install** is therefore expected and harmless.

## Building from source

See [`BUILD.md`](BUILD.md). Short version:

```bash
tar xzf source.tar.gz
export THEOS=~/theos
cd source
make package FINALPACKAGE=1
```

Requires Theos with the `iPhoneOS16.5.sdk` — Xcode's own SDK lacks the private
framework stubs this project links against.

## Why not Veency?

Veency does not work on modern iOS:

- The most actively maintained fork (`Torrekie/Veency`, last commit 2022-12-04)
  still lists **"iOS11+ support" as an unchecked TODO**
- The upstream source host `git.saurik.com` is offline (HTTP 503) — both
  `veency.git` and its `iphone-api` submodule live there
- Veency is a MobileSubstrate tweak, so it needs a tweak injection layer
- Its screen capture (CoreSurface / IOMobileFramebuffer) and touch injection
  (GSEvent) rely on APIs that changed in iOS 13

TrollVNC is the maintained modern equivalent and needs no injection layer.

## License

TrollVNC is **GPLv2** — see `COPYING` inside `source.tar.gz`. Upstream:
<https://github.com/OwnGoalStudio/TrollVNC> by 82Flex. The complete
corresponding source is included as `source.tar.gz`.
