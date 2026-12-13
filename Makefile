.PHONY: help ssh status build-builder build-initramfs build-boot build-display deploy-display deploy-init update vault-create vault-open vault-close vault-status flash-boot-ssh flash-boot-download flash-recovery-download

ROOT := $(CURDIR)
HEIMDALL := ./tools/Heimdall/build/bin/heimdall
SSH_KEY := keys/s10_ed25519
SSH_OPTS := -i $(SSH_KEY) -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
S10_HOST := root@172.16.42.1

help:
	@echo "Samsung Galaxy S10 (SM-G9730) Bare-Metal Debian 12 — Makefile"
	@echo ""
	@echo "  make ssh                    - Open SSH shell on S10 (172.16.42.1)"
	@echo "  make status                 - Show live S10 CPU, RAM, Disk, Net, Battery"
	@echo "  make build-builder          - Build Docker ARM64 builder image"
	@echo "  make build-initramfs        - Rebuild out/initramfs.cpio.gz"
	@echo "  make build-boot             - Pack out/s10-debian-boot.img (requires initramfs)"
	@echo "  make build-display          - Compile out/s10-display (AMOLED DRM dashboard)"
	@echo "  make deploy-display         - Build, upload, and restart s10-display on S10"
	@echo "  make deploy-init            - Install device scripts on S10 from this folder, no GitHub needed (keeps .bak)"
	@echo "  make update                 - Push to GitHub, then pull + install on S10 (USB, Wi-Fi or Tailscale)"
	@echo "  make vault-create           - Create the encrypted data volume /srv/assistant (asks for a passphrase)"
	@echo "  make vault-open             - Open the encrypted volume after a reboot (also: vault-close, vault-status)"
	@echo "  make flash-boot-ssh         - Flash out/s10-debian-boot.img over SSH and reboot"
	@echo "  make flash-boot-download    - Flash out/s10-debian-boot.img via Download Mode"
	@echo "  make flash-recovery-download- Flash out/s10-twrp-u8.img via Download Mode"

ssh:
	@./s10-ssh.sh

status:
	@./s10-ssh.sh "uname -a; echo '---'; free -h; echo '---'; df -h / /vendor; echo '---'; ip -br a; echo '---'; echo -n 'Battery: '; cat /sys/class/power_supply/battery/capacity; cat /sys/class/power_supply/battery/status"

build-builder:
	docker build --platform linux/arm64 -f Dockerfile.builder -t s10-linux-builder .

build-initramfs:
	docker run --rm --platform linux/arm64 -v "$(ROOT)":/work -v s10_initramfs:/build s10-linux-builder /work/scripts/build_initramfs.sh

build-boot: build-initramfs
	python3 scripts/mkbootimg.py \
	  --kernel out/stock_kernel_noskip \
	  --ramdisk out/initramfs.cpio.gz \
	  --cmdline "console=null androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 swiotlb=2048 androidboot.usbcontroller=a600000.dwc3 firmware_class.path=/vendor/firmware_mnt/image loop.max_part=7 androidboot.selinux=permissive" \
	  --base 0x00000000 \
	  --kernel_offset 0x00008000 \
	  --ramdisk_offset 0x02000000 \
	  --second_offset 0x00000000 \
	  --tags_offset 0x01E00000 \
	  --pagesize 4096 \
	  --header_version 1 \
	  --os_version 402653554 \
	  --board "RILRI20B008" \
	  --output out/s10-debian-boot.img

build-display:
	docker run --rm --platform linux/arm64 -v "$(ROOT)":/work s10-linux-builder gcc -O2 -I/usr/include/libdrm /work/scripts/s10_display.c -o /work/out/s10-display

deploy-display: build-display
	ssh $(SSH_OPTS) $(S10_HOST) "pkill s10-display 2>/dev/null || true"
	scp $(SSH_OPTS) out/s10-display $(S10_HOST):/usr/local/bin/s10-display
	ssh $(SSH_OPTS) $(S10_HOST) "chmod +x /usr/local/bin/s10-display && nohup setsid /usr/local/bin/s10-display </dev/null >/var/log/s10-display.log 2>&1 &"

deploy-init:
	COPYFILE_DISABLE=1 tar --no-xattrs -cf - scripts device | ./s10-ssh.sh "rm -rf /opt/s10-staging && mkdir -p /opt/s10-staging && tar -xf - -C /opt/s10-staging && /opt/s10-staging/scripts/s10-install.sh"

update:
	git push
	@./s10-ssh.sh s10-update

vault-create vault-open vault-close vault-status:
	@./s10-ssh.sh s10-vault $(subst vault-,,$@)

flash-boot-ssh:
	scp $(SSH_OPTS) out/s10-debian-boot.img $(S10_HOST):/tmp/boot.img
	ssh $(SSH_OPTS) $(S10_HOST) "dd if=/tmp/boot.img of=/dev/sda21 bs=1048576 && sync && rm -f /tmp/boot.img && reboot -f"

flash-boot-download:
	$(HEIMDALL) flash --BOOT out/s10-debian-boot.img --verbose --stdout-errors

flash-recovery-download:
	$(HEIMDALL) flash --RECOVERY out/s10-twrp-u8.img --no-reboot --verbose --stdout-errors
