#!/bin/bash
# Installed on the S10 as /usr/local/sbin/s10-update: pull the latest code from GitHub and install it.
# Run it by hand (over SSH / Tailscale, or "make update" on the Mac). It is deliberately not on a timer:
# whatever is in the repository runs as root on this phone.
set -euo pipefail
REPO=/opt/phone-ai-agent
URL=https://github.com/nzulkaynarov/Phone_AI_Agent.git

if [ ! -d "$REPO/.git" ]; then
    git clone "$URL" "$REPO"
else
    BEFORE=$(git -C "$REPO" rev-parse --short HEAD)
    git -C "$REPO" pull --ff-only
    echo "code: $BEFORE -> $(git -C "$REPO" rev-parse --short HEAD)"
fi
exec "$REPO/scripts/s10-install.sh"
