#!/bin/bash
# =============================================================================
#  Step 3 — build the cross-toolchain and temporary tools (LFS ch. 5 + 6)
#  Run on the host:  sudo ./scripts/3-toolchain.sh
#
#  This wrapper only starts 3-toolchain-lfs.sh as the unprivileged `lfs`
#  user, with a clean environment (nothing from the host leaks in).
#  Takes roughly 1-3 hours.
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"
need_root
"$(dirname "$0")/mount.sh" >/dev/null
[ -d "$SRC/ft_linux" ] || die "run 2-prepare.sh first"
# Once chroot.sh has run (stage 4 started), stage 3 is finished for good:
# skip it quietly, so run-all.sh can go on to the next stages.
if [ -f "$STAMP_DIR/host-chown" ]; then
    ok "stage 3 already done (the system was handed to root by stage 4), skipping"
    exit 0
fi

# Debian/Ubuntu ship a global bashrc that could pollute the build environment.
[ -e /etc/bash.bashrc ] && warn "/etc/bash.bashrc exists — ignored, since the build shell is non-interactive"

rm -rf "$SRC/ft_linux"
cp -a "$REPO_DIR" "$SRC/ft_linux"

if command -v runuser >/dev/null; then
    runuser -u lfs -- env -i HOME=/home/lfs TERM="${TERM:-linux}" LFS="$LFS" \
        /bin/bash "$SRC/ft_linux/scripts/3-toolchain-lfs.sh"
else
    su lfs -s /bin/bash -c "env -i HOME=/home/lfs TERM='${TERM:-linux}' LFS='$LFS' \
        /bin/bash '$SRC/ft_linux/scripts/3-toolchain-lfs.sh'"
fi

ok "Temporary system ready. Next: sudo ./scripts/chroot.sh 4-chroot-tools.sh"
