#!/bin/bash
# Installed on the S10 as /usr/local/sbin/s10-vault (make deploy-init).
# Encrypted data volume for the assistant: a LUKS2 container file mounted at /srv/assistant.
# The passphrase is typed by the owner and is stored nowhere; after every reboot run "make vault-open".
set -e
export DM_DISABLE_UDEV=1   # no udev on this system
IMG=${S10_VAULT_IMG:-/srv/assistant.luks}
NAME=${S10_VAULT_NAME:-assistant}
MNT=${S10_VAULT_MNT:-/srv/assistant}

do_mount() {
    mkdir -p "$MNT"
    mount -o noatime "/dev/mapper/$NAME" "$MNT"
    chmod 700 "$MNT"
}

case "${1:-status}" in
    create)
        [ -e "$IMG" ] && { echo "$IMG already exists - refusing to overwrite"; exit 1; }
        truncate -s "${2:-20G}" "$IMG"
        chmod 600 "$IMG"
        cryptsetup luksFormat --type luks2 --batch-mode --verify-passphrase "$IMG" || { rm -f "$IMG"; exit 1; }
        echo "Enter the same passphrase once more to open the volume:"
        cryptsetup open "$IMG" "$NAME"
        mkfs.ext4 -q -L assistant "/dev/mapper/$NAME"
        do_mount
        echo "Created and mounted: $MNT"
        ;;
    open)
        mountpoint -q "$MNT" && { echo "Already open: $MNT"; exit 0; }
        [ -e "/dev/mapper/$NAME" ] || cryptsetup open "$IMG" "$NAME"
        do_mount
        echo "Opened: $MNT"
        ;;
    close)
        mountpoint -q "$MNT" && umount "$MNT"
        [ -e "/dev/mapper/$NAME" ] && cryptsetup close "$NAME"
        echo "Closed"
        ;;
    status)
        if mountpoint -q "$MNT"; then echo "OPEN: $MNT"; df -h "$MNT" | tail -1
        elif [ -e "$IMG" ]; then echo "CLOSED (run: make vault-open)"
        else echo "NOT CREATED (run: make vault-create)"; fi
        ;;
    *)
        echo "usage: s10-vault create [SIZE]|open|close|status"; exit 2
        ;;
esac
