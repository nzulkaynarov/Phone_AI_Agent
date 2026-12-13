#!/bin/bash
set -euo pipefail

# Runs inside Docker (linux/arm64) to build a native Bare-Metal Debian 12 (Bookworm) ARM64 rootfs
ROOT="/build/debian_root"
OUT_TAR="/work/out/debian-bookworm-arm64-s10.tar.gz"

rm -rf "$ROOT"
mkdir -p "$ROOT"

echo ">>> Bootstrapping Debian 12 (Bookworm) ARM64..."
debootstrap --arch=arm64 --variant=minbase --no-check-gpg \
    --include=systemd-sysv,udev,kmod,openssh-server,iproute2,iputils-ping,dnsmasq,wpasupplicant,iw,wireless-tools,sudo,nano,vim-tiny,curl,wget,git,htop,tmux,kbd,console-setup,fbset,ca-certificates,net-tools,usbutils,pciutils,evtest,locales,tzdata,dbus,procps,e2fsprogs,parted,bash-completion,less \
    bookworm "$ROOT" https://deb.debian.org/debian

echo ">>> Configuring Debian system for Samsung Galaxy S10 (SM-G9730)..."

echo "s10-debian" > "$ROOT/etc/hostname"
cat > "$ROOT/etc/hosts" << 'EOF'
127.0.0.1   localhost
127.0.1.1   s10-debian
::1         localhost ip6-localhost ip6-loopback
EOF

cat > "$ROOT/etc/apt/sources.list" << 'EOF'
deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
EOF

cat > "$ROOT/etc/fstab" << 'EOF'
/dev/sda31  /        ext4  rw,noatime,errors=remount-ro  0 1
/dev/sda26  /vendor  ext4  ro,nofail                     0 0
EOF

mkdir -p "$ROOT/vendor" "$ROOT/etc/wifi" "$ROOT/root/.ssh"

# Disable dnsmasq default system-wide auto-start (we launch a dedicated instance on usb0)
rm -f "$ROOT/etc/systemd/system/multi-user.target.wants/dnsmasq.service"

# Configure SSH
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin prohibit-password/' "$ROOT/etc/ssh/sshd_config"
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication no/' "$ROOT/etc/ssh/sshd_config"
if [ -f /work/keys/s10_ed25519.pub ]; then
    cp /work/keys/s10_ed25519.pub "$ROOT/root/.ssh/authorized_keys"
    chmod 700 "$ROOT/root/.ssh"
    chmod 600 "$ROOT/root/.ssh/authorized_keys"
fi

# USB Gadget + DHCP + Firmware setup script run on boot
cat > "$ROOT/usr/local/sbin/s10-hw-init.sh" << 'EOF'
#!/bin/bash
set -e

# 1. Ensure configfs + USB Gadget (CDC ECM + ACM) are active
mount -t configfs none /sys/kernel/config 2>/dev/null || true
G="/sys/kernel/config/usb_gadget/g1"
if [ ! -d "$G" ] || [ -z "$(cat "$G/UDC" 2>/dev/null)" ]; then
    UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)
    if [ -n "$UDC" ]; then
        mkdir -p "$G/strings/0x409" "$G/configs/b.1/strings/0x409"
        echo 0x1d6b > "$G/idVendor"
        echo 0x0104 > "$G/idProduct"
        echo 0x02   > "$G/bDeviceClass"
        echo 0x06   > "$G/bDeviceSubClass"
        echo 0x00   > "$G/bDeviceProtocol"
        echo "S10-SMG9730" > "$G/strings/0x409/serialnumber"
        echo "Samsung-S10-Linux" > "$G/strings/0x409/manufacturer"
        echo "Galaxy S10 Debian Linux" > "$G/strings/0x409/product"
        echo "ECM" > "$G/configs/b.1/strings/0x409/configuration"
        echo 500 > "$G/configs/b.1/MaxPower"
        mkdir -p "$G/functions/ecm.usb0"
        echo "02:10:97:30:00:01" > "$G/functions/ecm.usb0/dev_addr"
        echo "02:10:97:30:00:02" > "$G/functions/ecm.usb0/host_addr"
        ln -sf "$G/functions/ecm.usb0" "$G/configs/b.1/f1"
        echo "$UDC" > "$G/UDC"
        sleep 1
    fi
fi

# 2. Configure usb0 static IP & DHCP for Mac/PC
ip link set lo up || true
if ip link show usb0 >/dev/null 2>&1; then
    ip link set usb0 up
    ip addr replace 172.16.42.1/24 dev usb0
    pkill -f "dnsmasq.*usb0" 2>/dev/null || true
    dnsmasq --interface=usb0 --bind-interfaces \
        --dhcp-range=172.16.42.2,172.16.42.20,255.255.255.0,12h \
        --port=0 --pid-file=/run/dnsmasq-usb0.pid
fi

# 3. Link Samsung vendor Wi-Fi firmware if /vendor is mounted
if [ -d /vendor/firmware ]; then
    ln -sf /vendor/firmware/bcmdhd_sta.bin_b1 /etc/wifi/bcmdhd_sta.bin 2>/dev/null || true
    ln -sf /vendor/firmware/bcmdhd_clm.blob /etc/wifi/bcmdhd_clm.blob 2>/dev/null || true
    for f in /vendor/etc/wifi/nvram_net.txt* /vendor/firmware/nvram_net.txt*; do
        [ -f "$f" ] && ln -sf "$f" /etc/wifi/nvram_net.txt && break
    done
fi

# 4. Keep framebuffer console readable
printf '\033[9;0]' > /dev/tty1 2>/dev/null || true
EOF
chmod 755 "$ROOT/usr/local/sbin/s10-hw-init.sh"

cat > "$ROOT/etc/systemd/system/s10-hw-init.service" << 'EOF'
[Unit]
Description=Samsung S10 Hardware & USB Gadget Init
After=local-fs.target
Before=ssh.service network.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/s10-hw-init.sh

[Install]
WantedBy=multi-user.target
EOF

# Configure users, locale, systemd services inside chroot
chroot "$ROOT" /bin/bash -c '
set -e
# No passwords: root and debian stay locked, login is by SSH key only
useradd -m -s /bin/bash -G sudo,video,input,audio,netdev debian || true
echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
update-locale LANG=en_US.UTF-8
systemctl enable s10-hw-init.service
systemctl enable ssh.service
systemctl enable getty@tty1.service
systemctl enable serial-getty@ttyGS0.service
# Keep boot fast: do not wait for external network
systemctl mask systemd-networkd-wait-online.service 2>/dev/null || true
'

# Copy SSH key for user debian too
if [ -f /work/keys/s10_ed25519.pub ]; then
    mkdir -p "$ROOT/home/debian/.ssh"
    cp /work/keys/s10_ed25519.pub "$ROOT/home/debian/.ssh/authorized_keys"
    chroot "$ROOT" chown -R debian:debian /home/debian/.ssh
    chmod 700 "$ROOT/home/debian/.ssh"
    chmod 600 "$ROOT/home/debian/.ssh/authorized_keys"
fi

# Marker read by initramfs to switch_root into Debian
touch "$ROOT/.debian_ready"

echo ">>> Packing Debian 12 ARM64 rootfs tarball..."
tar -C "$ROOT" --numeric-owner -czf "$OUT_TAR" .
ls -lh "$OUT_TAR"
