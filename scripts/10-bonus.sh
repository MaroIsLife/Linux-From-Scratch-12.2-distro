#!/bin/bash
# =============================================================================
#  Step 10 (bonus) — host side. Downloads the bonus sources, then builds them
#  inside the chroot with 10-bonus-build.sh.
#
#    sudo ./scripts/10-bonus.sh
#
#  The 5 bonus items (details in README, "Bonus"):
#    1. Xorg  — the X server: draws windows, reads keyboard and mouse
#    2. dwm   — a tiny tiling window manager (one C file, configured in C)
#    3. st    — a tiny terminal for X, from the same authors as dwm
#    4. htop  — an interactive process viewer
#    5. sudo  — lets a normal user (your login) run admin commands
#
#  Run it after stage 8, BEFORE taking the disk checksum.
# =============================================================================
ON_HOST=1
STAGE=bonus
source "$(dirname "$0")/lib.sh"
need_root
check_login
"$(dirname "$0")/mount.sh" >/dev/null

[ -x "$LFS/usr/bin/wget" ] || die "finish stage 8 (8-extras.sh) first"

dest="$SRC/bonus"
mkdir -p "$dest"
info "Downloading the bonus sources into $dest"

# Each line of bonus/sources.list: "<md5 or ->  <url>". Already-downloaded
# files are skipped, and every file with a known md5 is verified.
while read -r sum url; do
    case "$sum" in ''|'#'*) continue ;; esac
    file="$dest/$(basename "$url")"
    if [ ! -s "$file" ]; then
        wget --no-verbose -O "$file.part" "$url" || die "download failed: $url"
        mv "$file.part" "$file"
    fi
    if [ "$sum" != - ]; then
        echo "$sum  $file" | md5sum -c --quiet - || die "bad checksum: $file (delete it and retry)"
    fi
    ok "$(basename "$file")"
done < "$REPO_DIR/bonus/sources.list"

"$(dirname "$0")/chroot.sh" 10-bonus-build.sh
