#!/bin/bash
# =============================================================================
#  Mount the target partitions on $LFS_MOUNT (safe to run many times).
#  Use it after every reboot of the host VM:  sudo ./scripts/mount.sh
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"
need_root

mkdir -p "$LFS"
mountpoint -q "$LFS"      || mount -v -t ext4 "$ROOT_PART" "$LFS"
mkdir -p "$LFS/boot"
mountpoint -q "$LFS/boot" || mount -v -t ext2 "$BOOT_PART" "$LFS/boot"
swapon --show=NAME --noheadings | grep -qx "$SWAP_PART" || swapon -v "$SWAP_PART"
ok "$ROOT_PART on $LFS, $BOOT_PART on $LFS/boot, swap $SWAP_PART on"
