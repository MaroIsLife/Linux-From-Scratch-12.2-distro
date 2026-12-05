#!/bin/bash
# =============================================================================
#  Submission: write the SHA-1 of the VM disk image into ./disk.sha1
#
#    ./scripts/checksum.sh ~/goinfre/ft_linux/lfs.vdi
#
#  Run it on the machine that holds the .vdi, with the VM SHUT DOWN.
#  Booting the VM changes the disk, so the checksum changes too: after
#  taking it, keep an untouched copy of the .vdi for the evaluation.
# =============================================================================
set -euo pipefail
[ $# -eq 1 ] && [ -f "$1" ] || { echo "usage: $0 <disk-image.vdi>"; exit 1; }

repo="$(cd "$(dirname "$0")/.." && pwd)"
echo "Hashing $1 (takes a while for a big disk)..."
sum=$(shasum < "$1" | awk '{print $1}')
echo "$sum" > "$repo/disk.sha1"
echo "$sum  -> written to disk.sha1 (commit and push it)"
