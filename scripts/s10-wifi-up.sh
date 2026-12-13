#!/bin/bash
# Installed on the S10 as /usr/local/sbin/s10-wifi-up.sh (started by s10-debian-init at boot).
# Wi-Fi credentials live only on the phone: /etc/wpa_supplicant/wpa_supplicant-wlan0.conf
[ -f /etc/wpa_supplicant/wpa_supplicant-wlan0.conf ] || exit 0
ip link set wlan0 up 2>/dev/null || true
pkill -x wpa_supplicant 2>/dev/null || true
wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant/wpa_supplicant-wlan0.conf -f /var/log/wpa_supplicant.log
for i in $(seq 1 15); do
    if wpa_cli -i wlan0 status 2>/dev/null | grep -q "wpa_state=COMPLETED"; then
        break
    fi
    sleep 1
done
dhclient -1 wlan0 2>/dev/null || dhclient wlan0 2>/dev/null || true
[ -x /usr/sbin/avahi-daemon ] && /usr/sbin/avahi-daemon -D 2>/dev/null || true
# Sync clock from an HTTP Date header (RTC is not usable on this device). HTTPS first; plain HTTP
# only as a fallback for when the clock is too wrong for certificate validation.
for URL in https://deb.debian.org http://deb.debian.org; do
    H_DATE=$(curl -fsI --max-time 5 "$URL" 2>/dev/null | grep -i "^date:" | sed "s/^[Dd]ate: //" | tr -d "\r" || true)
    if [ -n "$H_DATE" ] && date -s "$H_DATE" >/dev/null 2>&1; then
        /sbin/fake-hwclock save 2>/dev/null || true
        break
    fi
done
