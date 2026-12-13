#!/bin/bash
set -euo pipefail

# Runs inside Docker (linux/arm64) with case-sensitive ext4 volume at /build
mkdir -p /build/out_bfd /work/out

if [ ! -d /build/kernel/.git ]; then
    echo ">>> Cloning kernel source into case-sensitive Linux volume /build/kernel..."
    git clone --local /work/kernel_src /build/kernel
fi

cd /build/kernel

# CRITICAL for Samsung S10 (SAR): bootloader injects "skip_initramfs" on BOOT partition!
sed -i 's/do_skip_initramfs = 1;/do_skip_initramfs = 0; \/* patched for Bare-Metal Linux *\//' init/initramfs.c

# Fix broken trailing .bss { RTIC_BSS } placement in vmlinux.lds.S for GNU ld
python3 -c '
p = "arch/arm64/kernel/vmlinux.lds.S"
s = open(p).read()
broken = "\t.bss : {\t\t\t/* bss segment\t\t*/\n         RTIC_BSS\n\t}"
if broken in s:
    s = s.replace(broken, "")
    s = s.replace("\tBSS_SECTION(0, 0, 0)", "\tBSS_SECTION(0, 0, 0)\n\t.bss.rtic : { RTIC_BSS }")
    open(p, "w").write(s)
    print("Patched vmlinux.lds.S RTIC_BSS placement")
'

if [ ! -f /build/out_bfd/.config ]; then
echo ">>> Configuring kernel for SM-G9730 (beyond1qlte CHNZH) + Bare-Metal Debian (GNU ld, no KASLR, no UH)..."
make O=/build/out_bfd ARCH=arm64 CC=clang LD=ld AR=ar NM=nm OBJCOPY=objcopy OBJDUMP=objdump STRIP=strip lineage_beyond1qlte_defconfig

CFG="/build/out_bfd/.config"
S="/build/kernel/scripts/config --file $CFG"

# Exact Hong Kong SM-G9730 board match
$S --disable MACH_BEYOND1QLTE_USA_SINGLE
$S --enable MACH_BEYOND1QLTE_CHNZH
$S --set-val WLAN_REGION_CODE 300

# CRITICAL boot stability fixes for custom kernel on SM-G9730 U8:
# - Disable KASLR/RELOCATABLE (avoids early head.S __relocate_kernel hang)
# - Disable Samsung uHypervisor hooks (avoids EL2 hypervisor hang on unsigned kernel)
# - Keep DRM_FBDEV_EMULATION disabled initially (matches stock SDE KMS)
$S --disable RANDOMIZE_BASE
$S --disable RELOCATABLE
$S --disable UH
$S --disable UH_RKP
$S --disable UH_LKM_BLOCK
$S --disable UH_LKMAUTH
$S --disable DRM_FBDEV_EMULATION

# Bare-metal Linux / Debian / systemd / Docker essentials
$S --enable DEVTMPFS
$S --enable DEVTMPFS_MOUNT
$S --enable TMPFS
$S --enable TMPFS_POSIX_ACL
$S --enable TMPFS_XATTR
$S --enable SYSVIPC
$S --enable POSIX_MQUEUE
$S --enable FHANDLE
$S --enable AUTOFS4_FS
$S --enable CGROUPS
$S --enable CGROUP_FREEZER
$S --enable CGROUP_PIDS
$S --enable CGROUP_DEVICE
$S --enable CPUSETS
$S --enable CGROUP_CPUACCT
$S --enable MEMCG
$S --enable CGROUP_SCHED
$S --enable BLK_CGROUP
$S --enable NAMESPACES
$S --enable UTS_NS
$S --enable IPC_NS
$S --enable USER_NS
$S --enable PID_NS
$S --enable NET_NS
$S --enable OVERLAY_FS
$S --enable VETH
$S --enable BRIDGE
$S --enable BRIDGE_NETFILTER
$S --enable IP_NF_NAT
$S --enable NF_NAT
$S --enable NETFILTER_XT_MATCH_ADDRTYPE
$S --enable NETFILTER_XT_MATCH_CONNTRACK
$S --enable EXT4_FS
$S --enable EXT4_FS_POSIX_ACL
$S --enable EXT4_FS_SECURITY
$S --enable VFAT_FS

# CRITICAL: allow non-root Debian users to access network sockets
$S --disable ANDROID_PARANOID_NETWORK

# Allow selinux=0 on kernel cmdline so Debian systemd runs cleanly without Android sepolicy
$S --enable SECURITY_SELINUX_BOOTPARAM
$S --set-val SECURITY_SELINUX_BOOTPARAM_VALUE 0

# USB Gadget networking (macOS native CDC ECM + NCM + Windows/Linux RNDIS + ACM serial)
$S --enable USB_CONFIGFS
$S --enable USB_CONFIGFS_ECM
$S --enable USB_CONFIGFS_NCM
$S --enable USB_CONFIGFS_RNDIS
$S --enable USB_CONFIGFS_ACM

# Virtual terminals (console)
$S --enable VT
$S --enable VT_CONSOLE
$S --enable HW_CONSOLE

# Update dependencies
make O=/build/out_bfd ARCH=arm64 CC=clang LD=ld AR=ar NM=nm OBJCOPY=objcopy OBJDUMP=objdump STRIP=strip olddefconfig
fi

echo ">>> Building Image-dtb and Image.gz-dtb with GNU ld and $(nproc) cores..."
make -j"$(nproc)" O=/build/out_bfd \
    ARCH=arm64 \
    CC=clang \
    LD=ld \
    AR=ar \
    NM=nm \
    OBJCOPY=objcopy \
    OBJDUMP=objdump \
    STRIP=strip \
    DTC_EXT=/usr/bin/dtc \
    Image-dtb Image.gz-dtb dtbs

cp -v /build/out_bfd/arch/arm64/boot/Image /work/out/
cp -v /build/out_bfd/arch/arm64/boot/Image-dtb /work/out/
cp -v /build/out_bfd/arch/arm64/boot/Image.gz-dtb /work/out/
cp -v /build/out_bfd/.config /work/out/kernel.config
ls -lh /work/out/Image*
