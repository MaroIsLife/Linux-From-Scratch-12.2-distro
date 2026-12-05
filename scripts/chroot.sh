#!/bin/bash
# =============================================================================
#  Enter the new system with chroot (LFS ch. 7.2-7.4).
#
#    sudo ./scripts/chroot.sh                 -> interactive shell inside
#    sudo ./scripts/chroot.sh 5-system.sh     -> run a script inside, then exit
#
#  "chroot" = change root: for the commands started here, "/" becomes
#  /mnt/lfs. They run on the host's kernel but only see the new system's files.
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"
need_root
"$(dirname "$0")/mount.sh" >/dev/null

[ -x "$LFS/usr/bin/bash" ] || die "no bash in $LFS yet — run 3-toolchain.sh first"

# 7.2 — from now on everything belongs to root, not to the lfs user (once).
if [ ! -f "$STAMP_DIR/host-chown" ]; then
    info "Giving the temporary system to root"
    chown --from lfs -R root:root "$LFS"/{usr,lib,var,etc,bin,sbin,tools}
    case $(uname -m) in x86_64) chown --from lfs -R root:root "$LFS/lib64" ;; esac
    touch "$STAMP_DIR/host-chown"
fi

# 7.3 — virtual kernel filesystems (the chroot needs /dev, /proc, /sys, /run)
mkdir -p "$LFS"/{dev,proc,sys,run}
mountpoint -q "$LFS/dev"     || mount -v --bind /dev "$LFS/dev"
mountpoint -q "$LFS/dev/pts" || mount -vt devpts devpts -o gid=5,mode=0620 "$LFS/dev/pts"
mountpoint -q "$LFS/proc"    || mount -vt proc proc "$LFS/proc"
mountpoint -q "$LFS/sys"     || mount -vt sysfs sysfs "$LFS/sys"
mountpoint -q "$LFS/run"     || mount -vt tmpfs tmpfs "$LFS/run"
if [ -h "$LFS/dev/shm" ]; then
    install -v -d -m 1777 "$LFS$(realpath /dev/shm)"
else
    mountpoint -q "$LFS/dev/shm" || mount -vt tmpfs -o nosuid,nodev tmpfs "$LFS/dev/shm"
fi

# Always give the chroot the latest version of the scripts.
rm -rf "$SRC/ft_linux"
cp -a "$REPO_DIR" "$SRC/ft_linux"

cmd=(/bin/bash --login)
if [ -n "${1-}" ]; then
    [ -f "$REPO_DIR/scripts/$1" ] || die "no such script: scripts/$1"
    cmd+=("/sources/ft_linux/scripts/$1")
    info "Running $1 inside the chroot"
fi

# 7.4 — enter
chroot "$LFS" /usr/bin/env -i \
    HOME=/root \
    TERM="${TERM:-linux}" \
    PS1='(lfs chroot) \u:\w\$ ' \
    PATH=/usr/bin:/usr/sbin \
    MAKEFLAGS="-j$(nproc)" \
    TESTSUITEFLAGS="-j$(nproc)" \
    "${cmd[@]}"
