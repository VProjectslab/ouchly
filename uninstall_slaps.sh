#!/bin/bash
# Completely removes the slap-detection root helper.  Run:  bash uninstall_slaps.sh
# Undoes everything install_slaps.sh created: the binary, the sudoers rule and
# the saved sensor baseline.
set -euo pipefail

DST_NEW="/Library/PrivilegedHelperTools/ouchly-sensord"
DST_OLD="/usr/local/libexec/ouchly-sensord"
BASELINE="/Library/PrivilegedHelperTools/ouchly-sensord.baseline"

echo "→ Removing (will ask for your password)"
for f in "$DST_NEW" "$DST_OLD" "$BASELINE"; do
    [ -e "$f" ] && sudo rm -f "$f" && echo "  removed $f"
done
[ -e /etc/sudoers.d/ouchly ] && sudo rm -f /etc/sudoers.d/ouchly && echo "  removed the sudoers rule"

echo "✓ Done. Slaps are off. Everything else (lid, charger) works without this."
echo
echo "Note: the baseline file held your sensors' factory values. The helper"
echo "restores them on every normal exit, so removing it now is fine. If Ouchly"
echo "was force-killed at some point and never got to restore them, reboot once"
echo "— that resets the sensors to their defaults."
