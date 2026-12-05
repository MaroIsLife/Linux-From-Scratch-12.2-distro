#!/bin/bash
# =============================================================================
#  Run the whole build, stage after stage, from the host.
#
#    sudo ./scripts/run-all.sh        # stages 0 -> 8
#    sudo ./scripts/run-all.sh 5      # resume at stage 5
#
#  Two stages still stop to ask you something: 1 (type the disk name before it
#  is erased) and 6 (root password). Every package is stamped when it
#  finishes, so after a failure you can simply launch this again.
# =============================================================================
set -e
here="$(cd "$(dirname "$0")" && pwd)"
from="${1:-0}"
[ "$(id -u)" = 0 ] || { echo "run as root: sudo $0 $*"; exit 1; }

# number | how to launch it
stages=(
    "0|$here/0-host-check.sh"
    "1|$here/1-partition.sh"
    "2|$here/2-prepare.sh"
    "3|$here/3-toolchain.sh"
    "4|$here/chroot.sh 4-chroot-tools.sh"
    "5|$here/chroot.sh 5-system.sh"
    "6|$here/chroot.sh 6-configure.sh"
    "7|$here/chroot.sh 7-kernel-grub.sh"
    "8|$here/chroot.sh 8-extras.sh"
)

t0=$SECONDS
for entry in "${stages[@]}"; do
    n="${entry%%|*}"
    cmd="${entry#*|}"
    [ "$n" -ge "$from" ] || continue
    # stage 1 wipes the disk: never redo it by accident when already partitioned
    if [ "$n" = 1 ] && [ "$from" -lt 1 ] && blkid -L lfs-root >/dev/null 2>&1; then
        echo ">>> stage 1 skipped: the target disk is already partitioned (run-all.sh 1 to force)"
        "$here/mount.sh"
        continue
    fi
    echo
    echo "################  stage $n  —  $(date +%H:%M)  ################"
    s=$SECONDS
    $cmd
    echo ">>> stage $n finished in $(( (SECONDS - s) / 60 )) min"
done

"$here/umount.sh" || true
echo
echo "All stages done in $(( (SECONDS - t0) / 3600 )) h $(( (SECONDS - t0) % 3600 / 60 )) min."
echo "Shut down, put lfs.vdi on SATA port 0, boot, then run /sources/ft_linux/scripts/9-verify.sh"
