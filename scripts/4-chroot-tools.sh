#!/bin/bash
# =============================================================================
#  Step 4 — inside the chroot: FHS directories, essential files and the last
#           temporary tools (LFS ch. 7.5 - 7.13)
#  Run:  sudo ./scripts/chroot.sh 4-chroot-tools.sh
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/chroot.sh $(basename "$0")"; exit 1; }
LFS=""
STAGE=ch7
source /sources/ft_linux/scripts/lib.sh
need_root
check_login

# 7.5 — the Filesystem Hierarchy Standard layout
fhs_dirs() {
    mkdir -pv /{boot,home,mnt,opt,srv}
    mkdir -pv /etc/{opt,sysconfig}
    mkdir -pv /lib/firmware
    mkdir -pv /media/{floppy,cdrom}
    mkdir -pv /usr/{,local/}{include,src}
    mkdir -pv /usr/lib/locale
    mkdir -pv /usr/local/{bin,lib,sbin}
    mkdir -pv /usr/{,local/}share/{color,dict,doc,info,locale,man}
    mkdir -pv /usr/{,local/}share/{misc,terminfo,zoneinfo}
    mkdir -pv /usr/{,local/}share/man/man{1..8}
    mkdir -pv /var/{cache,local,log,mail,opt,spool}
    mkdir -pv /var/lib/{color,misc,locate}
    ln -sfv /run /var/run
    ln -sfv /run/lock /var/lock
    install -dv -m 0750 /root
    install -dv -m 1777 /tmp /var/tmp
}

# 7.6 — users, groups, log files
essential_files() {
    ln -sfv /proc/self/mounts /etc/mtab

    cat > /etc/hosts <<EOF
127.0.0.1  localhost.localdomain localhost
127.0.1.1  ${LOGIN}.localdomain ${LOGIN}
::1        localhost ip6-localhost ip6-loopback
EOF

    cat > /etc/passwd <<"EOF"
root:x:0:0:root:/root:/bin/bash
bin:x:1:1:bin:/dev/null:/usr/bin/false
daemon:x:6:6:Daemon User:/dev/null:/usr/bin/false
messagebus:x:18:18:D-Bus Message Daemon User:/run/dbus:/usr/bin/false
uuidd:x:80:80:UUID Generation Daemon User:/dev/null:/usr/bin/false
nobody:x:65534:65534:Unprivileged User:/dev/null:/usr/bin/false
EOF

    cat > /etc/group <<"EOF"
root:x:0:
bin:x:1:daemon
sys:x:2:
kmem:x:3:
tape:x:4:
tty:x:5:
daemon:x:6:
floppy:x:7:
disk:x:8:
lp:x:9:
dialout:x:10:
audio:x:11:
video:x:12:
utmp:x:13:
cdrom:x:15:
adm:x:16:
messagebus:x:18:
input:x:24:
mail:x:34:
kvm:x:61:
uuidd:x:80:
wheel:x:97:
users:x:999:
nogroup:x:65534:
EOF

    touch /var/log/{btmp,lastlog,faillog,wtmp}
    chgrp -v utmp /var/log/lastlog
    chmod -v 664  /var/log/lastlog
    chmod -v 600  /var/log/btmp
}

# gettext: tools and libraries for translating program messages (temporary version)
gettext_t() {
    ./configure --disable-shared
    make
    cp -v gettext-tools/src/{msgfmt,msgmerge,xgettext} /usr/bin
}

# bison: parser generator (the GNU yacc), used to build compilers and tools (temporary version)
bison_t() {
    ./configure --prefix=/usr
    make
    make install
}

# perl: scripting language used by many build systems (temporary version)
perl_t() {
    local pv
    pv=$(ver 'perl-[0-9]*.tar.*' | cut -d. -f1,2)      # e.g. 5.40
    sh Configure -des -D prefix=/usr -D vendorprefix=/usr -D useshrplib \
        -D privlib="/usr/lib/perl5/$pv/core_perl"   -D archlib="/usr/lib/perl5/$pv/core_perl" \
        -D sitelib="/usr/lib/perl5/$pv/site_perl"   -D sitearch="/usr/lib/perl5/$pv/site_perl" \
        -D vendorlib="/usr/lib/perl5/$pv/vendor_perl" -D vendorarch="/usr/lib/perl5/$pv/vendor_perl"
    # Configure could not test locales (none exist yet at this stage) and left
    # PERL_LC_ALL_* undefined, which Perl 5.40.0 can't compile. Give it glibc's
    # real answer: setlocale(LC_ALL) uses name=value; pairs.
    if ! grep -q '^#define PERL_LC_ALL_USES_NAME_VALUE_PAIRS' config.h; then
        sed -i "s/^d_perl_lc_all_uses_name_value_pairs=.*/d_perl_lc_all_uses_name_value_pairs='define'/" config.sh
        sh config_h.SH        # regenerate config.h from config.sh
    fi
    make
    make install
}

# python: scripting language; meson and many build tools need it (temporary version)
python_t() {
    ./configure --prefix=/usr --enable-shared --without-ensurepip
    make
    make install
}

# texinfo: tools for GNU documentation (info pages, makeinfo) (temporary version)
texinfo_t() {
    ./configure --prefix=/usr
    make
    make install
}

# util-linux: system tools: mount, fdisk, lsblk, dmesg, agetty... (temporary version)
util_linux_t() {
    mkdir -pv /var/lib/hwclock
    ./configure --libdir=/usr/lib --runstatedir=/run \
        --disable-chfn-chsh --disable-login --disable-nologin --disable-su \
        --disable-setpriv --disable-runuser --disable-pylibmount --disable-static \
        --disable-liblastlog2 --without-python \
        ADJTIME_PATH=/var/lib/hwclock/adjtime
    make
    make install
}

# 7.13 — remove things only needed to build the temporary tools
cleanup_t() {
    rm -rf /usr/share/{info,man,doc}/*
    find /usr/{lib,libexec} -name \*.la -delete
    rm -rf /tools
}

step  fhs-dirs        fhs_dirs
step  essential-files essential_files
build gettext    'gettext-[0-9]*.tar.*'    gettext_t
build bison      'bison-[0-9]*.tar.*'      bison_t
build perl       'perl-[0-9]*.tar.*'       perl_t
build python     'Python-[0-9]*.tar.xz'    python_t
build texinfo    'texinfo-[0-9]*.tar.*'    texinfo_t
build util-linux 'util-linux-[0-9]*.tar.*' util_linux_t
step  cleanup    cleanup_t

ok "Chapter 7 done. Next: sudo ./scripts/chroot.sh 5-system.sh"
