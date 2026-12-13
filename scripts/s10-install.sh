#!/bin/bash
# Runs ON the S10 from a copy of this repo (git clone or "make deploy-init" staging):
# installs the device scripts and service configs. Init changes apply on the next boot.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd /usr/local/sbin

# The PID 1 init lives as a heredoc inside build_initramfs.sh (single source of truth)
sed -n '/^cat > "\$ROOT\/etc\/s10-debian-init" << .DEBIAN_INIT.$/,/^DEBIAN_INIT$/p' \
    "$SRC/scripts/build_initramfs.sh" | sed '1d;$d' > s10-debian-init.new
cp "$SRC/scripts/s10-wifi-up.sh" s10-wifi-up.sh.new

# Validate everything before replacing anything: a broken PID 1 script means a boot loop
[ -s s10-debian-init.new ] || { echo "init extraction is empty - aborting"; exit 1; }
for f in s10-debian-init s10-wifi-up.sh; do
    bash -n "$f.new"
done
for f in s10-debian-init s10-wifi-up.sh; do
    chmod 755 "$f.new"
    if [ -e "$f" ] && ! cmp -s "$f" "$f.new"; then
        cp -p "$f" "$f.bak"
        echo "updated: $f (previous version kept as $f.bak)"
    fi
    mv "$f.new" "$f"   # rename, so the running PID 1 keeps reading its old file
done

install -m 755 "$SRC/scripts/s10-vault.sh" s10-vault
install -m 755 "$SRC/scripts/s10-update.sh" s10-update
install -m 644 "$SRC"/device/etc/supervisor/conf.d/*.conf /etc/supervisor/conf.d/
if [ -S /run/supervisor.sock ] || [ -S /var/run/supervisor.sock ]; then
    supervisorctl reread >/dev/null
    supervisorctl update   # restarts only services whose config changed
fi
sync
echo "Installed from $SRC ($(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo 'no git'))"
