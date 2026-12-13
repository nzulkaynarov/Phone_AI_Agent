#!/bin/bash
# SSH into the S10: USB first, then Wi-Fi (mDNS), then Tailscale (works from any network).
# Override the Tailscale device name with S10_TAILSCALE_NAME if it is not "s10".
DIR="$(cd "$(dirname "$0")" && pwd)"
KEY="$DIR/keys/s10_ed25519"
OPTS="-i $KEY -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

HOST=""
if ping -c 1 -W 400 172.16.42.1 >/dev/null 2>&1; then
    HOST="172.16.42.1"
elif ping -c 1 -W 800 s10-debian.local >/dev/null 2>&1; then
    HOST="s10-debian.local"
else
    HOST="$(tailscale ip -4 "${S10_TAILSCALE_NAME:-s10}" 2>/dev/null | head -n 1)"
    [ -n "$HOST" ] || { echo "S10 not reachable: no USB, no Wi-Fi mDNS, no Tailscale" >&2; exit 1; }
fi

# A command run from a real terminal gets a TTY, so passphrase prompts (s10-vault) work
[ $# -gt 0 ] && [ -t 0 ] && OPTS="$OPTS -t"

exec ssh $OPTS "root@${HOST}" "$@"
