#!/bin/bash
# =============================================================================
#  Step 1 — partition + format the target disk, then mount it (LFS ch. 2.4-2.7)
#
#    <disk>1  /boot   ext2   (BOOT_SIZE)   GRUB + kernel live here
#    <disk>2  swap           (SWAP_SIZE)
#    <disk>3  /       ext4   (rest)        everything else
#
#  Run on the host:  sudo ./scripts/1-partition.sh
#  !!! THIS ERASES $LFS_DISK !!!
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"
need_root

[ -b "$LFS_DISK" ] || die "$LFS_DISK is not a block device (check LFS_DISK in config.sh)"

# Refuse to touch the disk the host is running from.
host_root_disk="/dev/$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null || true)"
[ "$host_root_disk" != "$LFS_DISK" ] || die "$LFS_DISK is the HOST's system disk! Pick the second disk."
if lsblk -no MOUNTPOINT "$LFS_DISK" | grep -q .; then
    die "a partition of $LFS_DISK is mounted. Run ./scripts/umount.sh first."
fi

lsblk "$LFS_DISK"
echo
echo "${c_red}Everything on $LFS_DISK will be DESTROYED.${c_off}"
read -r -p "Type the disk name ($LFS_DISK) to continue: " answer
[ "$answer" = "$LFS_DISK" ] || die "aborted"

info "Creating an MBR (dos) partition table"
wipefs -a "$LFS_DISK"
sfdisk "$LFS_DISK" <<EOF
label: dos
,${BOOT_SIZE},L,*
,${SWAP_SIZE},S
,,L
EOF
partprobe "$LFS_DISK" 2>/dev/null || true
udevadm settle 2>/dev/null || sleep 2

info "Creating filesystems"
mkfs.ext2 -F -L lfs-boot "$BOOT_PART"
mkswap      -L lfs-swap "$SWAP_PART"
mkfs.ext4 -F -L lfs-root "$ROOT_PART"

"$(dirname "$0")/mount.sh"
lsblk -f "$LFS_DISK"
ok "Disk ready. Next: sudo ./scripts/2-prepare.sh"
