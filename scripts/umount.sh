#!/bin/bash
# =============================================================================
#  Unmount everything under $LFS_MOUNT (virtual filesystems too) + swapoff.
#  Run before shutting the host down or before booting the new system.
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"
need_root

mountpoint -q "$LFS" && umount -v -R "$LFS"
swapoff "$SWAP_PART" 2>/dev/null || true
ok "unmounted"
