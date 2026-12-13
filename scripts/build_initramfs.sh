#!/bin/bash
set -euo pipefail

# Runs inside Docker (linux/arm64)
ROOT="/build/initramfs_root"
rm -rf "$ROOT"
mkdir -p "$ROOT"/{bin,sbin,etc/dropbear,proc,sys,dev,dev/pts,run,tmp,newroot,usr/bin,usr/sbin,lib,var/lib/misc,var/run,root/.ssh}

# Copy static busybox and install applets
cp /bin/busybox "$ROOT/bin/busybox"
chmod 755 "$ROOT/bin/busybox"
for app in sh ash mount umount switch_root ls cat echo ps kill killall sleep mkdir rmdir rm cp mv ln chmod chown mknod mdev \
           ip ifconfig route udhcpd udhcpc ping nc tar gzip gunzip dd head tail grep sed awk cut tr wc df du free \
           dmesg uname blkid fdisk lsblk find xargs vi less more clear reset poweroff reboot halt sync chroot \
           setsid cttyhack getty login passwd stat touch date env expr seq basename dirname readlink realpath hostname; do
    ln -sf /bin/busybox "$ROOT/bin/$app"
done
ln -sf /bin/busybox "$ROOT/sbin/init"

# Helper to copy dynamically linked binaries with their shared libraries
copy_bin() {
    local bin="$1"
    local dst="$2"
    cp -L "$bin" "$ROOT$dst"
    chmod 755 "$ROOT$dst"
    ldd "$bin" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^\//) print $i}' | while read -r lib; do
        mkdir -p "$ROOT$(dirname "$lib")"
        [ -e "$ROOT$lib" ] || cp -L "$lib" "$ROOT$lib"
    done
}

copy_bin /usr/sbin/dropbear /usr/sbin/dropbear
copy_bin /usr/bin/dropbearkey /usr/bin/dropbearkey
copy_bin /sbin/mke2fs /sbin/mke2fs
ln -sf /sbin/mke2fs "$ROOT/sbin/mkfs.ext4"
copy_bin /sbin/e2fsck /sbin/e2fsck
ln -sf /sbin/e2fsck "$ROOT/sbin/fsck.ext4"
copy_bin /sbin/resize2fs /sbin/resize2fs

# NSS libs for dropbear user lookup
for lib in /lib/aarch64-linux-gnu/libnss_files.so.2 /lib/aarch64-linux-gnu/libnss_compat.so.2; do
    if [ -e "$lib" ]; then
        mkdir -p "$ROOT$(dirname "$lib")"
        cp -L "$lib" "$ROOT$lib"
    fi
done

# Persistent SSH host keys
mkdir -p /work/keys
if [ ! -f /work/keys/dropbear_ed25519_host_key ]; then
    dropbearkey -t ed25519 -f /work/keys/dropbear_ed25519_host_key
fi
cp /work/keys/dropbear_ed25519_host_key "$ROOT/etc/dropbear/dropbear_ed25519_host_key"
chmod 600 "$ROOT/etc/dropbear/dropbear_ed25519_host_key"

if [ -f /work/keys/s10_ed25519.pub ]; then
    cp /work/keys/s10_ed25519.pub "$ROOT/root/.ssh/authorized_keys"
    chmod 700 "$ROOT/root/.ssh"
    chmod 600 "$ROOT/root/.ssh/authorized_keys"
fi

cat > "$ROOT/etc/passwd" << 'EOF'
root:x:0:0:root:/root:/bin/sh
EOF

# Rescue-mode root password is read from keys/rescue_password (never committed)
[ -s /work/keys/rescue_password ] || { echo "Create keys/rescue_password (one line) before building"; exit 1; }
HASH=$(python3 -c 'import crypt; print(crypt.crypt(open("/work/keys/rescue_password").read().strip(), crypt.mksalt(crypt.METHOD_SHA512)))')
cat > "$ROOT/etc/shadow" << EOF
root:${HASH}:19000:0:99999:7:::
EOF
chmod 600 "$ROOT/etc/shadow"

cat > "$ROOT/etc/group" << 'EOF'
root:x:0:
EOF

cat > "$ROOT/etc/shells" << 'EOF'
/bin/sh
/bin/ash
EOF

cat > "$ROOT/etc/nsswitch.conf" << 'EOF'
passwd: files
group: files
shadow: files
EOF

cat > "$ROOT/etc/udhcpd.conf" << 'EOF'
start 172.16.42.2
end 172.16.42.10
interface ncm0
opt subnet 255.255.255.0
opt lease 86400
lease_file /var/lib/misc/udhcpd.leases
EOF
touch "$ROOT/var/lib/misc/udhcpd.leases"

# Bare-Metal Debian 12 PID 1 init script (installed into /newroot right before switch_root)
cat > "$ROOT/etc/s10-debian-init" << 'DEBIAN_INIT'
#!/bin/bash
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
export TERM=xterm-256color

exec >/var/log/s10-boot.log 2>&1
echo "=== Samsung S10 Bare-Metal Debian 12 Boot ==="
date

hostname s10-debian

# Ensure core virtual filesystems & device nodes exist (works with or without devtmpfs)
mount -o remount,dev /dev 2>/dev/null || true
rm -f /dev/null /dev/zero /dev/random /dev/urandom /dev/tty /dev/ptmx
mknod -m 666 /dev/null c 1 3
mknod -m 666 /dev/zero c 1 5
mknod -m 666 /dev/tty c 5 0
mknod -m 666 /dev/ptmx c 5 2
mknod -m 666 /dev/random c 1 8
mknod -m 666 /dev/urandom c 1 9
mkdir -p /dev/pts /dev/shm /run/sshd /run/dbus /var/run /tmp
chmod 1777 /tmp /dev/shm
mount -t devpts -o gid=5,mode=620 devpts /dev/pts 2>/dev/null || mount -t devpts devpts /dev/pts 2>/dev/null || true
mount -t tmpfs tmpfs /dev/shm 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true

# Mount stock vendor partition read-only for firmware blobs
mkdir -p /vendor
mount -t ext4 -o ro /dev/sda26 /vendor 2>/dev/null || true

# RTC is not usable on this device: restore the last saved time so TLS works before any network sync
[ -x /sbin/fake-hwclock ] && /sbin/fake-hwclock load || true

# The kernel boots with the "performance" governor on all cores (38-40C idle); use schedutil instead
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo schedutil > "$p/scaling_governor" 2>/dev/null || true
done

# Detect USB Ethernet interface (usb0 or ncm0) brought up by initramfs
NETDEV=""
for d in usb0 ncm0 rndis0; do
    if ip link show "$d" >/dev/null 2>&1; then
        NETDEV="$d"
        break
    fi
done

ip link set lo up || true
if [ -n "$NETDEV" ]; then
    ip link set "$NETDEV" up || true
    ip addr replace 172.16.42.1/24 dev "$NETDEV" || true
    echo "USB Ethernet active on $NETDEV (172.16.42.1/24)"
    pkill -x dnsmasq 2>/dev/null || true
    dnsmasq --interface="$NETDEV" --bind-interfaces \
        --dhcp-range=172.16.42.2,172.16.42.20,255.255.255.0,12h \
        --dhcp-option=3 --dhcp-option=6 --port=0 --pid-file=/run/dnsmasq-usb.pid || true
fi

# Start D-Bus
if [ -x /usr/bin/dbus-daemon ]; then
    /usr/bin/dbus-daemon --system --fork || true
fi

# Generate OpenSSH host keys if not yet present, then start OpenSSH server (-D avoids daemon())
ssh-keygen -A 2>/dev/null || true
/usr/sbin/sshd -D -E /var/log/sshd.log </dev/null &
[ -x /usr/local/bin/s10-display ] && /usr/local/bin/s10-display </dev/null >/var/log/s10-display.log 2>&1 &
[ -x /usr/local/sbin/s10-wifi-up.sh ] && /usr/local/sbin/s10-wifi-up.sh </dev/null >/var/log/s10-wifi.log 2>&1 &
# Process supervisor for long-running services (/etc/supervisor/conf.d/*.conf: tailscaled, ...)
[ -x /usr/bin/supervisord ] && /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf </dev/null >/dev/null 2>&1 &

echo "=== S10 Bare-Metal Debian 12 READY ==="
ip -br a

# Keep PID 1 alive and reap zombies forever
trap 'echo "Rebooting..."; /sbin/fake-hwclock save 2>/dev/null; sync; umount -a -r 2>/dev/null; reboot -f' TERM INT
TICK=0
while true; do
    sleep 10
    # Check the listener by pidfile: "pgrep -x sshd" also matches session children,
    # so a dead listener was never restarted while any SSH session stayed open.
    if ! { read -r SSHD_PID < /run/sshd.pid && kill -0 "$SSHD_PID"; } 2>/dev/null; then
        /usr/sbin/sshd -D -E /var/log/sshd.log </dev/null &
    fi
    if [ -x /usr/bin/supervisord ] && ! { read -r SUP_PID < /run/supervisord.pid && kill -0 "$SUP_PID"; } 2>/dev/null; then
        /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf </dev/null >/dev/null 2>&1 &
    fi
    # Save the clock hourly (no cron on this system yet)
    TICK=$((TICK + 1))
    if [ "$TICK" -ge 360 ]; then
        TICK=0
        /sbin/fake-hwclock save 2>/dev/null || true
    fi
done
DEBIAN_INIT
chmod 755 "$ROOT/etc/s10-debian-init"

# Main /init script
cat > "$ROOT/init" << 'EOF'
#!/bin/sh
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || {
    mount -t tmpfs tmpfs /dev
    mknod -m 600 /dev/console c 5 1 2>/dev/null || true
    mknod -m 666 /dev/null c 1 3 2>/dev/null || true
    mknod -m 666 /dev/zero c 1 5 2>/dev/null || true
    mknod -m 666 /dev/ptmx c 5 2 2>/dev/null || true
    mknod -m 666 /dev/random c 1 8 2>/dev/null || true
    mknod -m 666 /dev/urandom c 1 9 2>/dev/null || true
    mdev -s 2>/dev/null || true
}
mkdir -p /dev/pts /dev/shm /run /tmp /sys/kernel/config
mount -t devpts devpts /dev/pts
mount -t tmpfs tmpfs /run
mount -t tmpfs tmpfs /tmp
mount -t configfs none /sys/kernel/config 2>/dev/null || true

# Redirect initramfs logs safely to /tmp/init.log (NEVER hijack fd 0/1/2 for daemons!)
exec </dev/null >/tmp/init.log 2>&1
echo "[s10-linux] Booting Samsung S10 Bare-Metal Linux: $(uname -r)"

sleep 1
# Re-scan block/USB devices after UFS finishes probing
mdev -s 2>/dev/null || true

setup_usb_gadget() {
    local G="/sys/kernel/config/usb_gadget/g1"
    local UDC=""
    for i in 1 2 3 4 5; do
        UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1)
        [ -n "$UDC" ] && break
        sleep 1
    done
    [ -z "$UDC" ] && { echo "[s10-linux] No UDC found!"; return 1; }

    for gdir in /sys/kernel/config/usb_gadget/*; do
        [ -f "$gdir/UDC" ] && echo "" > "$gdir/UDC" 2>/dev/null || true
    done

    mkdir -p "$G"
    echo 0x04e8 > "$G/idVendor"
    echo 0x6860 > "$G/idProduct"
    echo 0x0400 > "$G/bcdDevice"
    echo 0x0200 > "$G/bcdUSB"

    mkdir -p "$G/strings/0x409"
    echo "S10-SMG9730" > "$G/strings/0x409/serialnumber"
    echo "SAMSUNG" > "$G/strings/0x409/manufacturer"
    echo "Galaxy S10 Debian Linux" > "$G/strings/0x409/product"

    mkdir -p "$G/configs/b.1/strings/0x409"
    echo "NCM" > "$G/configs/b.1/strings/0x409/configuration"
    echo 500 > "$G/configs/b.1/MaxPower"

    if mkdir -p "$G/functions/ecm.usb0" 2>/dev/null; then
        echo 0x02 > "$G/bDeviceClass"
        echo 0x06 > "$G/bDeviceSubClass"
        echo 0x00 > "$G/bDeviceProtocol"
        echo "02:10:97:30:00:01" > "$G/functions/ecm.usb0/dev_addr"
        echo "02:10:97:30:00:02" > "$G/functions/ecm.usb0/host_addr"
        ln -sf "$G/functions/ecm.usb0" "$G/configs/b.1/f1"
        NETDEV="usb0"
    elif mkdir -p "$G/functions/ncm.0" 2>/dev/null; then
        echo 0x02 > "$G/bDeviceClass"
        echo 0x0d > "$G/bDeviceSubClass"
        echo 0x00 > "$G/bDeviceProtocol"
        echo "02:10:97:30:00:01" > "$G/functions/ncm.0/dev_addr" 2>/dev/null || true
        echo "02:10:97:30:00:02" > "$G/functions/ncm.0/host_addr" 2>/dev/null || true
        ln -sf "$G/functions/ncm.0" "$G/configs/b.1/f1"
        NETDEV="ncm0"
    fi

    echo "$UDC" > "$G/UDC"
    sleep 1

    for d in usb0 ncm0 rndis0; do
        if ip link show "$d" >/dev/null 2>&1; then
            NETDEV="$d"
            break
        fi
    done

    ip link set lo up
    ip link set "$NETDEV" up 2>/dev/null || true
    ip addr flush dev "$NETDEV" 2>/dev/null || true
    ip addr add 172.16.42.1/24 dev "$NETDEV" 2>/dev/null || true
    sed -i "s/^interface .*/interface $NETDEV/" /etc/udhcpd.conf
    udhcpd /etc/udhcpd.conf 2>/dev/null || true
    echo "[s10-linux] USB Ethernet ($NETDEV) up at 172.16.42.1"
}

setup_usb_gadget

CMDLINE=$(cat /proc/cmdline)
RESCUE=0
case "$CMDLINE" in
    *s10.mode=rescue*) RESCUE=1 ;;
esac

if [ "$RESCUE" = "0" ]; then
    echo "[s10-linux] Looking for Bare-Metal Debian 12 rootfs on /dev/sda31..."
    for i in 1 2 3 4 5; do
        [ -b /dev/sda31 ] && break
        mdev -s 2>/dev/null || true
        sleep 1
    done
    if [ -b /dev/sda31 ] && mount -t ext4 -o rw,noatime /dev/sda31 /newroot; then
        if [ -f /newroot/.debian_ready ]; then
            echo "[s10-linux] Debian 12 rootfs mounted! Switching root..."
            mkdir -p /newroot/usr/local/sbin /newroot/var/log
            if [ ! -f /newroot/usr/local/sbin/s10-debian-init ]; then
                cp /etc/s10-debian-init /newroot/usr/local/sbin/s10-debian-init
                chmod 755 /newroot/usr/local/sbin/s10-debian-init
            fi

            # Stop initramfs udhcpd before Debian dnsmasq starts (keep ncm0/usb0 link UP!)
            killall udhcpd 2>/dev/null || true
            umount /sys/kernel/config 2>/dev/null || true
            umount /dev/pts 2>/dev/null || true
            umount /tmp 2>/dev/null || true
            mount --move /dev /newroot/dev
            mount --move /proc /newroot/proc
            mount --move /sys /newroot/sys
            mount --move /run /newroot/run
            exec switch_root /newroot /usr/local/sbin/s10-debian-init
        fi
        umount /newroot 2>/dev/null || true
    fi
fi

# Fallback Rescue Mode: start Dropbear in foreground mode (-F) properly isolated from stdio
echo "[s10-linux] Starting Dropbear SSH (fallback rescue) on 172.16.42.1:22..."
/usr/sbin/dropbear -F -E -r /etc/dropbear/dropbear_ed25519_host_key -P /run/dropbear.pid -p 22 </dev/null >/tmp/dropbear.log 2>&1 &

while true; do
    sleep 30
done
EOF
chmod 755 "$ROOT/init"

mkdir -p /work/out
(cd "$ROOT" && find . | cpio -H newc -o --quiet | gzip -9 > /work/out/initramfs.cpio.gz)
ls -lh /work/out/initramfs.cpio.gz
