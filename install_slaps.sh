#!/bin/bash
# One-time setup for slap detection. Run on your Mac:  bash install_slaps.sh
#
# WHY THIS IS NEEDED. On Apple Silicon the accelerometer is visible to root
# only, so slaps are read by a separate tiny helper binary. To avoid a password
# prompt every time Ouchly starts, this script installs ONE sudo rule that
# covers that single file and nothing else.
#
# READ THIS BEFORE RUNNING — you are about to grant passwordless root to a
# binary, and you should not take anyone's word for it, including mine:
#
# 1. The helper goes to /Library/PrivilegedHelperTools, a system directory
#    owned by root. Its parent /Library carries the sticky bit, so an ordinary
#    user can neither overwrite the file nor swap the directory around it.
#    The older /usr/local path was unsafe: on Macs with Homebrew that folder
#    belongs to the user and could be renamed wholesale, slipping a different
#    binary under the sudo rule.
# 2. The rule is pinned to the file's SHA-256. sudo checks the hash before
#    every run and refuses a substituted binary. You can verify this yourself:
#    the README shows the exact command.
# 3. Arguments are forbidden — that is what the empty quotes in the rule mean.
#    The helper cannot be talked into doing anything else.
# 4. The rule is validated with `visudo -c` BEFORE it goes live, as a
#    root-owned staging file, and only then moved into /etc/sudoers.d. A broken
#    file there breaks sudo for the whole machine — and repairing it would
#    itself need sudo, so the only way back would be Recovery Mode.
# 5. The rule text never passes through a file your account can write, so it
#    cannot be swapped for something wider while the script runs.
#
# What the helper actually does with root: reads HID reports from the motion
# sensor and prints impact events to stdout. It opens no files, spawns no
# processes, touches no network. Source: Sources/OuchlySensord/main.swift.
#
# To undo everything:  bash uninstall_slaps.sh
#
# The app's "Enable slaps" button runs this same script through the standard
# macOS password dialog, already as root. In that case it passes two
# arguments: the helper inside the app bundle, and the account the rule is
# for (as root, `id -un` would say "root", which is the wrong account).
set -euo pipefail
cd "$(dirname "$0")"

SRC="${1:-dist/Ouchly.app/Contents/MacOS/ouchly-sensord}"
U="${2:-$(id -un)}"
DIR="/Library/PrivilegedHelperTools"
DST="$DIR/ouchly-sensord"

[ -f "$SRC" ] || { echo "Helper not found. Build first:  bash build.sh"; exit 1; }

# The account name goes straight into a sudoers line, so it must be a plain
# existing account name: no spaces, commas or anything sudoers would parse.
# Root never needs the rule.
if ! [[ "$U" =~ ^[A-Za-z0-9._-]+$ ]] || ! id -u "$U" >/dev/null 2>&1 || [ "$U" = "root" ]; then
    echo "ABORTED: '$U' is not a valid account for the rule."
    exit 1
fi

echo "=== Checking the install path is safe ==="
for p in /Library "$DIR"; do
    [ -e "$p" ] || continue
    owner=$(stat -f '%Su' "$p")
    perms=$(stat -f '%Sp' "$p")
    if [ "$owner" != "root" ]; then
        echo "ABORTED: $p is owned by '$owner', not root."
        echo "A sudo rule pointing into a user-writable path would be a hole."
        exit 1
    fi
    # What actually matters is whether someone who is NOT root can replace
    # things here. Two safe shapes exist and both are normal:
    #   drwxr-xr-x  — nobody but root can write at all
    #   drwxrwxr-t  — the admin group can write, but the sticky bit "t" stops
    #                 anyone but the owner renaming or deleting what is inside
    # Dangerous is the combination: group/other may write AND no sticky bit.
    # (An earlier version demanded the sticky bit outright and aborted on
    # perfectly safe drwxr-xr-x machines.)
    group_w="${perms:5:1}"
    other_w="${perms:8:1}"
    sticky="${perms:9:1}"
    if { [ "$group_w" = "w" ] || [ "$other_w" = "w" ]; } \
       && [ "$sticky" != "t" ] && [ "$sticky" != "T" ]; then
        echo "ABORTED: $p is writable by non-root accounts (mode $perms)"
        echo "and has no sticky bit. The helper could be swapped out there."
        exit 1
    fi
    echo "  $p — owned by root, mode $perms ✓"
done

echo
echo "→ Installing the helper (will ask for your password)"
sudo install -o root -g wheel -m 755 -d "$DIR"
sudo install -o root -g wheel -m 755 "$SRC" "$DST"

# The hash is taken from the INSTALLED file, not from the copy in dist/.
# dist/ belongs to the user and is writable: between copying and hashing its
# contents could be swapped, and the rule would then describe a file that is
# not the one sitting in /Library.
HASH=$(sudo shasum -a 256 "$DST" | awk '{print $1}')

echo "→ Preparing and validating the sudo rule"
# The rule text NEVER passes through a user-owned file.
#
# It used to go via mktemp: between writing it and sudo reading it, any process
# running as your user could rewrite that file — including into
# "user ALL=(ALL) NOPASSWD: ALL". visudo would have validated it happily.
# Piping into `sudo tee` keeps the bytes in this script's memory until they
# land in a root-owned file.
STAGING=/etc/ouchly-sudoers.staging
printf '%s ALL=(root) NOPASSWD: sha256:%s %s ""\n' "$U" "$HASH" "$DST" \
    | sudo tee "$STAGING" >/dev/null
sudo chmod 440 "$STAGING"
sudo chown root:wheel "$STAGING"

# Validate BEFORE it goes live. The reverse order is tempting but dangerous:
# a broken file in /etc/sudoers.d breaks sudo for the whole machine, and then
# the rollback command — which needs sudo — cannot run either. That leaves
# Recovery Mode as the only way back.
if ! sudo visudo -c -f "$STAGING" >/dev/null 2>&1; then
    sudo rm -f "$STAGING"
    echo "ABORTED: the rule failed validation. Nothing was installed, sudo untouched."
    exit 1
fi

sudo install -o root -g wheel -m 440 "$STAGING" /etc/sudoers.d/ouchly
sudo rm -f "$STAGING"

# Second check, now against the whole configuration: this catches conflicts
# with rules that already exist, which a file checked in isolation cannot show.
if ! sudo visudo -c >/dev/null 2>&1; then
    sudo rm -f /etc/sudoers.d/ouchly
    echo "ABORTED: the rule conflicts with existing sudo config and was removed."
    exit 1
fi
echo "  rule is valid and installed ✓"

echo
echo "=== Proof, not promises ==="
echo "helper ownership (must be root wheel):"
ls -l "$DST"
echo
echo "exactly what your account may now run without a password:"
sudo -n -l "$DST" 2>/dev/null || echo "  (checking needs a password on first run — that is normal)"
echo
echo "✓ Done. Restart Ouchly and slaps will work."
echo "  To remove:  bash uninstall_slaps.sh"
