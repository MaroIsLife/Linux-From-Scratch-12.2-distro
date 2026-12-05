#!/bin/bash
# =============================================================================
#  Step 8 — the "Beyond LFS" layer. The LFS book stops at a bootable system;
#  the subject also wants the machine to fetch and build software on its own.
#
#    1. CA certificates  -> lets TLS verify https:// servers
#    2. wget             -> the download tool the subject suggests
#    3. curl (+libcurl)  -> second downloader, and git needs libcurl for https
#    4. git              -> clone repositories directly on the distro
#
#  Run:  sudo ./scripts/chroot.sh 8-extras.sh
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/chroot.sh $(basename "$0")"; exit 1; }
LFS=""
STAGE=extra
source /sources/ft_linux/scripts/lib.sh
need_root

# Mozilla's list of trusted root certificates (the copy curl.se publishes).
# OpenSSL was built with --openssldir=/etc/ssl, so /etc/ssl/cert.pem is the
# file it reads by default; the two links are for tools that look elsewhere.
ca_f() {
    install -dv /etc/ssl/certs
    install -vm644 /sources/cacert.pem /etc/ssl/cert.pem
    ln -sfv ../cert.pem /etc/ssl/certs/ca-certificates.crt
    ln -sfv ../cert.pem /etc/ssl/certs/ca-bundle.crt
}

# libpsl (public-suffix cookie checks) is optional and not installed: skip it.
wget_f() {
    ./configure --prefix=/usr --sysconfdir=/etc --with-ssl=openssl --without-libpsl
    make
    make install
}

# curl + libcurl: second download tool; git needs libcurl for https://
curl_f() {
    ./configure --prefix=/usr --disable-static --with-openssl \
        --without-libpsl --enable-threaded-resolver \
        --with-ca-bundle=/etc/ssl/cert.pem
    make
    make install
}

# Perl modules of git go next to the other site-wide Perl modules.
git_f() {
    local pv; pv=$(perl -e 'printf "%vd", $^V' | cut -d. -f1,2)
    ./configure --prefix=/usr --with-gitconfig=/etc/gitconfig --with-python=python3
    make
    make perllibdir="/usr/lib/perl5/$pv/site_perl" install
}

step  ca-certificates ca_f
build wget 'wget-[0-9]*.tar.*' wget_f
build curl 'curl-[0-9]*.tar.*' curl_f
build git  'git-[0-9]*.tar.*'  git_f

ok "Extras installed. Leave the chroot, run sudo ./scripts/umount.sh, then boot the new disk (README)."
