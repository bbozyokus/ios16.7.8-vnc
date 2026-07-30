#!/usr/bin/env bash
#
# TrollVNC installer - run this from your Mac.
# Installs the VNC server on a jailbroken iPhone (palera1n rootful),
# configures it, starts it and verifies over the network that it works.
#
# Usage:  ./install.sh
#         ./install.sh --ip 192.168.1.100 --user mobile --vnc-pass 'yourpass'
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------------------------------------------------------------- defaults
DEFAULT_USER="mobile"
DEFAULT_VNC_PORT="5901"
DEFAULT_NAME="iPhone"
GENERATED_PASS=0

IP=""
SSH_USER=""
SSH_PASS=""
VNC_PASS=""
VNC_PORT=""
VNC_NAME=""
WITH_UI="ask"

# ---------------------------------------------------------------- output style
if [ -t 1 ]; then
    C_OK=$'\033[0;32m'; C_ERR=$'\033[0;31m'; C_WARN=$'\033[0;33m'
    C_INFO=$'\033[0;36m'; C_BOLD=$'\033[1m'; C_OFF=$'\033[0m'
else
    C_OK=""; C_ERR=""; C_WARN=""; C_INFO=""; C_BOLD=""; C_OFF=""
fi

ok()    { printf '%s[ OK ]%s %s\n'   "$C_OK"   "$C_OFF" "$1"; }
fail()  { printf '%s[FAIL]%s %s\n'   "$C_ERR"  "$C_OFF" "$1" >&2; }
warn()  { printf '%s[WARN]%s %s\n'   "$C_WARN" "$C_OFF" "$1"; }
step()  { printf '\n%s==>%s %s%s%s\n' "$C_INFO" "$C_OFF" "$C_BOLD" "$1" "$C_OFF"; }

die() {
    fail "$1"
    printf '\n%s INSTALLATION FAILED %s\n' "$C_ERR" "$C_OFF" >&2
    exit 1
}

# ---------------------------------------------------------------- arguments
while [ $# -gt 0 ]; do
    case "$1" in
        --ip)        IP="${2:-}"; shift 2 ;;
        --user)      SSH_USER="${2:-}"; shift 2 ;;
        --pass)      SSH_PASS="${2:-}"; shift 2 ;;
        --vnc-pass)  VNC_PASS="${2:-}"; shift 2 ;;
        --vnc-port)  VNC_PORT="${2:-}"; shift 2 ;;
        --name)      VNC_NAME="${2:-}"; shift 2 ;;
        --with-ui)   WITH_UI="yes"; shift ;;
        --no-ui)     WITH_UI="no"; shift ;;
        -h|--help)
            sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
            printf '\nOptions:\n'
            printf '  --ip ADDRESS      iPhone IP address\n'
            printf '  --user USERNAME   SSH username (default: %s)\n' "$DEFAULT_USER"
            printf '  --pass PASSWORD   SSH password (prompted if omitted)\n'
            printf '  --vnc-pass PASS   VNC password (prompted; random if left empty)\n'
            printf '  --vnc-port PORT   VNC port (default: %s)\n' "$DEFAULT_VNC_PORT"
            printf '  --name NAME       Desktop name shown to VNC clients\n'
            printf '  --with-ui         Also install ellekit + preferenceloader (Settings pane)\n'
            printf '  --no-ui           Skip the UI packages without asking\n'
            exit 0 ;;
        *) die "Unknown option: $1  (see --help)" ;;
    esac
done

# ---------------------------------------------------------------- prerequisites
step "Prerequisites"

DEB="$(ls "$SCRIPT_DIR"/com.82flex.trollvnc_*.deb 2>/dev/null | head -1)"
[ -n "$DEB" ] || die "No .deb package found in $SCRIPT_DIR"
ok "Package: $(basename "$DEB")"

SSHPASS_BIN="$(command -v sshpass 2>/dev/null || true)"
EXPECT_BIN="$(command -v expect 2>/dev/null || true)"
if [ -n "$SSHPASS_BIN" ]; then
    ok "Password transport: sshpass"
elif [ -n "$EXPECT_BIN" ]; then
    ok "Password transport: expect"
else
    die "Either sshpass or expect is required. Install with:  brew install sshpass"
fi

# ---------------------------------------------------------------- input
step "Connection details"

while [ -z "$IP" ]; do
    read -r -p "iPhone IP address: " IP
done
if ! printf '%s' "$IP" | grep -qE '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'; then
    warn "'$IP' does not look like an IPv4 address, trying anyway."
fi

if [ -z "$SSH_USER" ]; then
    read -r -p "SSH username [$DEFAULT_USER]: " SSH_USER
    SSH_USER="${SSH_USER:-$DEFAULT_USER}"
fi

if [ -z "$SSH_PASS" ]; then
    read -r -s -p "SSH password: " SSH_PASS; echo
fi
[ -n "$SSH_PASS" ] || die "SSH password cannot be empty."

if [ -z "$VNC_PASS" ]; then
    read -r -p "VNC password (leave empty to generate one): " VNC_PASS
fi
if [ -z "$VNC_PASS" ]; then
    # Better a random password than a default one everybody knows.
    VNC_PASS="$(LC_ALL=C tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c 8)"
    GENERATED_PASS=1
    ok "Generated VNC password: $VNC_PASS"
fi
# Classic VNC authentication only uses the first 8 characters.
if [ ${#VNC_PASS} -gt 8 ]; then
    warn "Only the first 8 characters of the VNC password are used: ${VNC_PASS:0:8}"
fi

VNC_PORT="${VNC_PORT:-$DEFAULT_VNC_PORT}"
VNC_NAME="${VNC_NAME:-$DEFAULT_NAME}"

if [ "$WITH_UI" = "ask" ]; then
    printf '\nThe "Settings > TrollVNC" pane and the Control Center toggle need\n'
    printf 'ellekit + preferenceloader on the device (tweak injection layer,\n'
    printf 'requires a respring afterwards). The VNC server itself does not.\n'
    read -r -p "Install them too? [y/N]: " answer
    case "$answer" in [yY]*) WITH_UI="yes" ;; *) WITH_UI="no" ;; esac
fi

# ---------------------------------------------------------------- ssh helpers
TMPDIR_LOCAL="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_LOCAL"' EXIT

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
          -o NumberOfPasswordPrompts=1 -o ConnectTimeout=15 -o LogLevel=ERROR)

if [ -z "$SSHPASS_BIN" ]; then
    # Password and command travel through the environment, so there is no
    # quoting to get wrong inside the expect script.
    cat > "$TMPDIR_LOCAL/run.exp" <<'EXPECT_EOF'
set timeout 600
set pass $env(VNC_SSH_PASS)
eval spawn -noecho [lrange $argv 0 end]
expect {
    -re "(P|p)assword:" { send -- "$pass\r"; exp_continue }
    -re "(yes/no)"      { send -- "yes\r";   exp_continue }
    eof
}
catch wait result
exit [lindex $result 3]
EXPECT_EOF
fi

# Run a command on the device; stdout/stderr are passed through.
remote() {
    if [ -n "$SSHPASS_BIN" ]; then
        "$SSHPASS_BIN" -p "$SSH_PASS" ssh "${SSH_OPTS[@]}" "$SSH_USER@$IP" "$@"
    else
        VNC_SSH_PASS="$SSH_PASS" "$EXPECT_BIN" "$TMPDIR_LOCAL/run.exp" \
            ssh "${SSH_OPTS[@]}" "$SSH_USER@$IP" "$@"
    fi
}

# Copy files to /tmp on the device.
push() {
    if [ -n "$SSHPASS_BIN" ]; then
        "$SSHPASS_BIN" -p "$SSH_PASS" scp "${SSH_OPTS[@]}" "$@" "$SSH_USER@$IP:/tmp/"
    else
        VNC_SSH_PASS="$SSH_PASS" "$EXPECT_BIN" "$TMPDIR_LOCAL/run.exp" \
            scp "${SSH_OPTS[@]}" "$@" "$SSH_USER@$IP:/tmp/"
    fi
}

# ---------------------------------------------------------------- connectivity
step "Connecting to the device ($SSH_USER@$IP)"

WHOAMI="$(remote 'id -un; uname -r' 2>&1)"; SSH_RC=$?
WHOAMI="$(printf '%s' "$WHOAMI" | tr -d '\r')"

if [ "$SSH_RC" -eq 5 ]; then
    # sshpass exit code 5 means authentication failure.
    fail "Wrong username or password ($SSH_USER@$IP)."
    die "Could not connect."
fi

if [ -z "$WHOAMI" ] || printf '%s' "$WHOAMI" | grep -qiE "denied|refused|timed out|not known|authentication"; then
    fail "SSH connection failed."
    RESPONSE="$(printf '%s' "$WHOAMI" | head -2 | tr '\n' ' ')"
    [ -n "$RESPONSE" ] && printf '   Device said: %s\n' "$RESPONSE"
    printf '   Check that the iPhone is awake and on the same network, that\n'
    printf '   openssh is installed, and that the IP/user/password are correct.\n'
    die "Could not connect."
fi
ok "Connected (user: $(printf '%s' "$WHOAMI" | head -1))"

REMOTE_USER="$(printf '%s' "$WHOAMI" | head -1)"
if [ "$REMOTE_USER" = "root" ]; then
    SUDO_PREFIX=""
else
    SUDO_PREFIX="sudo -S -k"
fi

# ---------------------------------------------------------------- upload
step "Uploading package and installer"

cat > "$TMPDIR_LOCAL/trollvnc-remote.sh" <<REMOTE_EOF
#!/bin/sh
# Runs on the device as root.
set -u
VNC_PASS='$VNC_PASS'
VNC_PORT='$VNC_PORT'
VNC_NAME='$VNC_NAME'
WITH_UI='$WITH_UI'
DEB='/tmp/$(basename "$DEB")'

# The first line lands behind the sudo password prompt, so start with a blank one.
echo ""
echo "--- dpkg"
dpkg -i --force-depends "\$DEB" 2>&1 | grep -vE "^\(Reading|^Preparing|^Unpacking|^Setting" || true

if [ ! -x /usr/bin/trollvncserver ]; then
    echo "REMOTE_RESULT=FAIL:binary_missing"
    exit 1
fi

if [ "\$WITH_UI" = "yes" ]; then
    echo "--- ui packages"
    apt-get update -qq 2>&1 | tail -2
    apt-get install -y ellekit preferenceloader 2>&1 | tail -5
fi

echo "--- settings"
PREFS=/var/mobile/Library/Preferences/com.82flex.trollvnc.plist
cat > "\$PREFS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Enabled</key>
    <true/>
    <key>DesktopName</key>
    <string>\$VNC_NAME</string>
    <key>Port</key>
    <integer>\$VNC_PORT</integer>
    <key>Scale</key>
    <real>1.0</real>
    <key>FrameRateSpec</key>
    <string>30-60</string>
    <key>ClipboardEnabled</key>
    <true/>
    <key>ViewOnly</key>
    <false/>
    <key>FullPassword</key>
    <string>\$VNC_PASS</string>
</dict>
</plist>
PLIST
chown mobile:mobile "\$PREFS" 2>/dev/null || true
chmod 600 "\$PREFS"

echo "--- daemon"
launchctl kickstart -k system/com.82flex.trollvnc 2>/dev/null \\
    || launchctl load -w /Library/LaunchDaemons/com.82flex.trollvnc.plist 2>/dev/null \\
    || true
sleep 4

if ps -eo comm | grep -q trollvncserver; then
    echo "REMOTE_RESULT=OK"
else
    echo "REMOTE_RESULT=FAIL:daemon_not_running"
fi
rm -f "\$DEB" /tmp/trollvnc-remote.sh
REMOTE_EOF

push "$DEB" "$TMPDIR_LOCAL/trollvnc-remote.sh" >/dev/null 2>&1 \
    || die "Could not copy files to the device (scp failed)."
ok "Files copied to /tmp"

# ---------------------------------------------------------------- install
step "Installing"

if [ -n "$SUDO_PREFIX" ]; then
    REMOTE_OUT="$(remote "echo '$SSH_PASS' | $SUDO_PREFIX sh /tmp/trollvnc-remote.sh" 2>&1 | tr -d '\r')"
else
    REMOTE_OUT="$(remote "sh /tmp/trollvnc-remote.sh" 2>&1 | tr -d '\r')"
fi

printf '%s\n' "$REMOTE_OUT" | grep -vE "REMOTE_RESULT|password for" | sed 's/^/   /'

case "$REMOTE_OUT" in
    *REMOTE_RESULT=OK*)
        ok "Package installed, daemon is running" ;;
    *REMOTE_RESULT=FAIL:binary_missing*)
        die "dpkg could not install the package (/usr/bin/trollvncserver is missing)." ;;
    *REMOTE_RESULT=FAIL:daemon_not_running*)
        die "Package installed but the daemon did not come up. Reboot the device and retry." ;;
    *)
        die "Unexpected installer output - see the device output above." ;;
esac

# ---------------------------------------------------------------- verification
step "Verifying over the network"

verify_python() {
    python3 - "$IP" "$VNC_PORT" <<'PYEOF' 2>/dev/null
import socket, sys
ip, port = sys.argv[1], int(sys.argv[2])
try:
    s = socket.create_connection((ip, port), timeout=10)
    banner = s.recv(12)
    if not banner.startswith(b"RFB "):
        print("FAIL:no_rfb"); sys.exit(0)
    s.sendall(b"RFB 003.008\n")
    count = s.recv(1)
    types = list(s.recv(count[0])) if count and count[0] else []
    s.close()
    print("OK:%s:%s" % (banner.decode().strip(), "auth" if 2 in types else "noauth"))
except Exception as exc:
    print("FAIL:%s" % type(exc).__name__)
PYEOF
}

RESULT=""
if command -v python3 >/dev/null 2>&1; then
    RESULT="$(verify_python)"
fi

if [ -z "$RESULT" ]; then
    # No python3: fall back to reading the RFB banner only.
    BANNER="$(nc -w 8 "$IP" "$VNC_PORT" </dev/null 2>/dev/null | head -c 12)"
    case "$BANNER" in
        RFB*) RESULT="OK:$BANNER:unknown" ;;
        *)    RESULT="FAIL:no_answer" ;;
    esac
fi

case "$RESULT" in
    OK:*)
        PROTO="$(printf '%s' "$RESULT" | cut -d: -f2)"
        AUTH="$(printf '%s' "$RESULT" | cut -d: -f3)"
        ok "VNC server is responding ($PROTO)"
        if [ "$AUTH" = "noauth" ]; then
            warn "The server allows UNAUTHENTICATED access! Check the settings file."
        elif [ "$AUTH" = "auth" ]; then
            ok "Password authentication is enabled"
        fi
        ;;
    FAIL:no_rfb)
        die "The port is open but does not speak VNC. Is another service listening?" ;;
    *)
        fail "Could not reach $IP:$VNC_PORT from this Mac."
        printf '   The daemon is running but the Mac cannot connect. Same network?\n'
        die "Verification failed." ;;
esac

# ---------------------------------------------------------------- summary
printf '\n%s INSTALLATION SUCCESSFUL %s\n\n' "$C_OK" "$C_OFF"
printf '  Address  : %svnc://%s:%s%s\n' "$C_BOLD" "$IP" "$VNC_PORT" "$C_OFF"
if [ "$GENERATED_PASS" -eq 1 ]; then
    printf '  Password : %s%s%s  (generated - write it down)\n' "$C_BOLD" "$VNC_PASS" "$C_OFF"
else
    printf '  Password : %s%s%s\n' "$C_BOLD" "$VNC_PASS" "$C_OFF"
fi
printf '\n  Connect with:\n'
printf '      open vnc://%s:%s\n' "$IP" "$VNC_PORT"
if [ "$WITH_UI" = "yes" ]; then
    printf '\n  %sUI packages installed:%s respring the device for the\n' "$C_WARN" "$C_OFF"
    printf '  "Settings > TrollVNC" pane to appear:  sudo sbreload\n'
fi
printf '\n'
