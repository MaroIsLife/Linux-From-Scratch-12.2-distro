#!/bin/bash
# =============================================================================
#  Step 2 — download all sources, create the base layout and the `lfs` user
#           (LFS ch. 3 + 4)
#  Run on the host:  sudo ./scripts/2-prepare.sh
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh" 
need_root
check_login 
mountpoint -q "$LFS" || die "$LFS is not mounted — run sudo ./scripts/mount.sh"
 
# --- 3.1  sources directory ---------------------------------------------------
info "Sources directory: $SRC"
mkdir -pv "$SRC"
chmod -v a+wt "$SRC"
 
# --- 3.2  download every package + patch listed by the LFS book ----------------
info "Downloading the LFS $LFS_VERSION package list"
cd "$SRC"
# The same list is published under two names; try each until one works.
fetch_list() {   # fetch_list <output-file> <url>...
    local out="$1" url; shift
    for url in "$@"; do
        wget -4 -q --tries=3 --timeout=30 -O "$out" "$url" && [ -s "$out" ] && { ok "$out ($url)"; return 0; }
    done
    rm -f "$out"
    die "could not download $out — check the Internet connection of the VM (ping 1.1.1.1)"
}
LFS_VIEW_URL="https://www.linuxfromscratch.org/lfs/view/$LFS_VERSION"
fetch_list wget-list-sysv "$LFS_DL_URL/wget-list" "$LFS_VIEW_URL/wget-list-sysv"
fetch_list md5sums        "$LFS_DL_URL/md5sums"   "$LFS_VIEW_URL/md5sums"

if md5sum -c --quiet md5sums >/dev/null 2>&1; then
    ok "all packages already downloaded and verified, skipping the download"
else
    info "Downloading packages (≈ 500 MB; re-run the script if it gets interrupted)"
    # A few servers may refuse or time out ("Connection refused"): that's only a
    # warning, every missing file is fetched from the LFS mirror just below.
    wget -4 --retry-connrefused --input-file=wget-list-sysv --continue --directory-prefix="$SRC" \
         --tries=3 --timeout=30 --no-verbose || warn "some downloads failed, trying the LFS mirror"
fi

info "Verifying checksums"
missing=$(md5sum -c md5sums 2>/dev/null | grep -v ': OK$' | cut -d: -f1 || true)
for f in $missing; do
    warn "re-downloading $f from the LFS mirror"
    rm -f "$f"
    wget -4 --retry-connrefused --no-verbose --tries=3 --timeout=30 "$LFS_MIRROR/$f" || true
done
md5sum -c --quiet md5sums || die "some files are still missing or corrupted (see above)"
ok "all LFS sources present and verified"

# --- extras for the defense: wget + CA certificates (HTTPS downloads) --------
info "Downloading extras (wget, curl, git, CA bundle)"
# fetch_extra <file> <url>...: try each server in turn (IPv4 only: VirtualBox
# NAT has no IPv6), retry on network errors, keep the file only if complete.
fetch_extra() {
    local out="$1" url; shift
    if [ -s "$out" ]; then
        # an earlier run may have left a half-downloaded archive: check it
        if [[ "$out" != *.tar.* ]] || tar -tf "$out" >/dev/null 2>&1; then
            ok "$out (already here)"; return 0
        fi
        warn "$out is incomplete, downloading it again"; rm -f "$out"
    fi
    for url in "$@"; do
        if wget -4 --retry-connrefused --tries=3 --timeout=30 --waitretry=5 --no-verbose -O "$out.part" "$url" \
           && { [[ "$out" != *.tar.* ]] || tar -tf "$out.part" >/dev/null 2>&1; }; then
            mv "$out.part" "$out"; ok "$out"; return 0
        fi
        warn "$url failed, trying the next server"
    done
    rm -f "$out.part"
    die "could not download $out — check the VM's Internet: ping -c3 1.1.1.1 ; ping -c3 curl.se"
}
fetch_extra "$(basename "$WGET_URL")" "$WGET_URL" \
    "https://ftpmirror.gnu.org/wget/$(basename "$WGET_URL")"
fetch_extra "$(basename "$CURL_URL")" "$CURL_URL" \
    "https://github.com/curl/curl/releases/download/$(basename "$CURL_URL" .tar.xz | tr .- _-)/$(basename "$CURL_URL")"
fetch_extra "$(basename "$GIT_URL")" "$GIT_URL" \
    "https://mirrors.edge.kernel.org/pub/software/scm/git/$(basename "$GIT_URL")"
fetch_extra cacert.pem "$CACERT_URL" "$CACERT_URL"
chown root:root "$SRC"/*

# --- 4.2  minimal directory layout -------------------------------------------
info "Creating the base directory layout"
mkdir -pv "$LFS"/{etc,var} "$LFS"/usr/{bin,lib,sbin}
for i in bin lib sbin; do
    [ -e "$LFS/$i" ] || ln -sv "usr/$i" "$LFS/$i"
done
case $(uname -m) in
    x86_64) mkdir -pv "$LFS/lib64" ;;
esac 
mkdir -pv "$LFS/tools"

# --- 4.3  the unprivileged `lfs` user (builds the temporary toolchain) --------
info "Creating the lfs user"
getent group lfs >/dev/null || groupadd lfs
id lfs &>/dev/null || useradd -s /bin/bash -g lfs -m -k /dev/null lfs
if [ ! -f "$STAMP_DIR/host-chown" ]; then   # not after chroot.sh gave it to root
    chown -v lfs "$LFS"/{usr{,/*},lib,var,etc,bin,sbin,tools}
    case $(uname -m) in
        x86_64) chown -v lfs "$LFS/lib64" ;;
    esac
fi

# --- copy this repo onto the target so the chroot can use it -----------------
info "Copying the build scripts to $SRC/ft_linux"
rm -rf "$SRC/ft_linux"
cp -a "$REPO_DIR" "$SRC/ft_linux"
mkdir -p "$BUILD_DIR" "$LOG_DIR" "$STAMP_DIR"
chmod 1777 "$BUILD_DIR" "$LOG_DIR" "$STAMP_DIR"

ok "Prepared. Next: sudo ./scripts/3-toolchain.sh"
