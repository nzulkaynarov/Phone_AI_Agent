#!/bin/bash
# Run this on Mac while S10 is plugged in (works offline — no internet needed!).
# Disables DHCP default-gateway/DNS advertisement on S10 so macOS keeps Wi-Fi internet.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "Waiting for S10 at 172.16.42.1..."
until ping -c 1 -W 1000 172.16.42.1 >/dev/null 2>&1; do
    sleep 1
done

echo "Connected! Patching dnsmasq on S10..."
"$DIR/s10-ssh.sh" '
set -e
grep -q "dhcp-option=3" /usr/local/sbin/s10-debian-init || \
  sed -i "s/--port=0/--dhcp-option=3 --dhcp-option=6 --port=0/" /usr/local/sbin/s10-debian-init
pkill -x dnsmasq 2>/dev/null || true
dnsmasq --interface=ncm0 --bind-interfaces \
  --dhcp-range=172.16.42.2,172.16.42.20,255.255.255.0,12h \
  --dhcp-option=3 --dhcp-option=6 \
  --port=0 --pid-file=/run/dnsmasq-usb.pid
sync
'
echo "Done! Unplug and replug USB cable once (or wait a few seconds) — Mac internet will now stay online!"
