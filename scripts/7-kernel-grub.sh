#!/bin/bash
# =============================================================================
#  Step 7 — make the system bootable (LFS ch. 10):
#    - /etc/fstab
#    - compile the Linux kernel  -> /boot/vmlinuz-<version>-<login>
#    - install GRUB              -> boots that kernel
#  Run:  sudo ./scripts/chroot.sh 7-kernel-grub.sh
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/chroot.sh $(basename "$0")"; exit 1; }
LFS=""
STAGE=ch10
source /sources/ft_linux/scripts/lib.sh
need_root
check_login

KVER=$(ver 'linux-[0-9]*.tar.*')           # e.g. 6.10.5
KREL="$KVER-$LOGIN"                         # e.g. 6.10.5-mougnou  (= uname -r)
KSRC="/usr/src/kernel-$KVER"                # subject: /usr/src/kernel-$(version)

for p in "$ROOT_PART" "$BOOT_PART" "$SWAP_PART"; do
    [ -b "$p" ] || die "$p not found inside the chroot (is /dev bind-mounted?)"
done
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_PART")
BOOT_UUID=$(blkid -s UUID -o value "$BOOT_PART")
SWAP_UUID=$(blkid -s UUID -o value "$SWAP_PART")
ROOT_PARTUUID=$(blkid -s PARTUUID -o value "$ROOT_PART")
[ -n "$ROOT_UUID" ] && [ -n "$BOOT_UUID" ] && [ -n "$SWAP_UUID" ] && [ -n "$ROOT_PARTUUID" ] \
    || die "could not read partition UUIDs with blkid"

# 10.2 — which partition is mounted where at boot.
# UUIDs (not /dev/sdX names) so it keeps working when the disk order changes.
fstab_f() {
    cat > /etc/fstab <<EOF
# file system                             mount-point  type      options             dump fsck
UUID=$ROOT_UUID  /            ext4      defaults            1    1
UUID=$BOOT_UUID  /boot        ext2      defaults            0    2
UUID=$SWAP_UUID  swap         swap      pri=1               0    0
proc            /proc        proc      nosuid,noexec,nodev 0    0
sysfs           /sys         sysfs     nosuid,noexec,nodev 0    0
devpts          /dev/pts     devpts    gid=5,mode=620      0    0
tmpfs           /run         tmpfs     defaults            0    0
devtmpfs        /dev         devtmpfs  mode=0755,nosuid    0    0
tmpfs           /dev/shm     tmpfs     nosuid,nodev        0    0
cgroup2         /sys/fs/cgroup cgroup2 nosuid,noexec,nodev 0    0
EOF
    cat /etc/fstab
}

# 10.3 — the kernel
kernel_f() {
    if [ ! -d "$KSRC" ]; then
        tar -xf "$(src 'linux-[0-9]*.tar.*')" -C /usr/src
        mv -v "/usr/src/linux-$KVER" "$KSRC"
        chown -R 0:0 "$KSRC"
    fi
    # The subject wants /usr/src/kernel-<ver>; the correction scale asks for
    # /usr/src/linux-<ver>. A symlink satisfies both.
    ln -sfnv "kernel-$KVER" "/usr/src/linux-$KVER"
    cd "$KSRC"
    make mrproper

    # Start from the default x86_64 config, then apply our changes.
    make defconfig
    local c=./scripts/config
    # -- the login in the version string: uname -r -> $KREL
    $c --set-str LOCALVERSION "-$LOGIN" --disable LOCALVERSION_AUTO
    $c --set-str DEFAULT_HOSTNAME "$LOGIN"
    # -- required by LFS / udev
    $c --disable WERROR
    $c --enable DEVTMPFS --enable DEVTMPFS_MOUNT
    $c --enable INOTIFY_USER --enable SIGNALFD --enable TMPFS --enable TMPFS_POSIX_ACL
    $c --enable FHANDLE --enable UNIX --enable SYSFS --enable PROC_FS --enable NET
    $c --enable DMIID --enable BLK_DEV_BSG
    $c --disable UEVENT_HELPER
    $c --enable CGROUPS --enable PSI
    # -- disks & filesystems: built IN (=y), the kernel needs them to find /
    $c --enable ATA --enable SATA_AHCI --enable ATA_PIIX --enable BLK_DEV_SD
    $c --enable EXT4_FS --enable EXT4_USE_FOR_EXT2 --enable SWAP
    $c --enable MSDOS_PARTITION
    # -- loadable modules: udev + kmod load these automatically at boot
    $c --enable MODULES --enable MODULE_UNLOAD
    $c --module E1000 --module E1000E          # VirtualBox network cards
    $c --module VIRTIO_NET
    $c --module ISO9660_FS --module FUSE_FS --module VFAT_FS
    # -- bonus (X server): VirtualBox graphics through KMS, keyboard/mouse events
    $c --enable DRM --enable DRM_FBDEV_EMULATION
    $c --module DRM_VMWGFX                     # "VMSVGA" adapter (VirtualBox default)
    $c --module DRM_VBOXVIDEO                  # "VBoxVGA" adapter
    $c --enable INPUT_EVDEV --enable INPUT_MOUSEDEV --enable MOUSE_PS2
    $c --enable HID_GENERIC --enable USB_HID   # VirtualBox USB tablet (mouse)
    # -- handy: /proc/config.gz
    $c --enable IKCONFIG --enable IKCONFIG_PROC
    make olddefconfig

    # Check the login suffix in .config now. (`make kernelrelease` can't be used
    # yet: it reads include/config/auto.conf, which only exists once the build
    # has started, and would print 6.10.5 without the suffix.)
    grep -qx "CONFIG_LOCALVERSION=\"-$LOGIN\"" .config \
        || die "CONFIG_LOCALVERSION is not \"-$LOGIN\" in .config"

    make

    # Now the build has run: confirm the real release before installing it.
    local rel; rel=$(make -s kernelrelease)
    [ "$rel" = "$KREL" ] || die "kernel release is '$rel', expected '$KREL'"

    make modules_install

    cp -fv arch/x86/boot/bzImage "/boot/vmlinuz-$KREL"
    cp -fv System.map "/boot/System.map-$KREL"
    cp -fv .config    "/boot/config-$KREL"
    install -d "/usr/share/doc/linux-$KVER"
    cp -r Documentation/* "/usr/share/doc/linux-$KVER" 2>/dev/null || true

    install -v -m755 -d /etc/modprobe.d
    cat > /etc/modprobe.d/usb.conf <<"EOF"
install ohci_hcd /sbin/modprobe ehci_hcd ; /sbin/modprobe -i ohci_hcd ; true
install uhci_hcd /sbin/modprobe ehci_hcd ; /sbin/modprobe -i uhci_hcd ; true
EOF
}

# 10.4 — GRUB
grub_install_f() {
    # BIOS mode, boot code in the MBR of the target disk.
    grub-install --target=i386-pc "$LFS_DISK"

    cat > /boot/grub/grub.cfg <<EOF
# Begin /boot/grub/grub.cfg
set default=0
set timeout=5

insmod part_msdos
insmod ext2
# Find the /boot partition by its UUID (works whatever the disk order is)
search --no-floppy --fs-uuid --set=root $BOOT_UUID

menuentry "$DISTRO_NAME - Linux $KREL" {
    linux /vmlinuz-$KREL root=PARTUUID=$ROOT_PARTUUID ro rootwait net.ifnames=0
}

menuentry "$DISTRO_NAME - Linux $KREL (single user / rescue)" {
    linux /vmlinuz-$KREL root=PARTUUID=$ROOT_PARTUUID ro rootwait net.ifnames=0 single
}
# End /boot/grub/grub.cfg
EOF
    cat /boot/grub/grub.cfg
}

step fstab        fstab_f
step kernel       kernel_f
step grub         grub_install_f

ls -l /boot
ok "Bootable! Next: sudo ./scripts/chroot.sh 8-extras.sh"
