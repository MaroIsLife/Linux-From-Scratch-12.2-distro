#!/bin/bash
# =============================================================================
#  Step 5 — build the FINAL system: every package, in LFS book order (ch. 8)
#  Run:  sudo ./scripts/chroot.sh 5-system.sh
#
#  The longest step (several hours). If a package fails, read its log in
#  /mnt/lfs/sources/logs/ch8-<name>.log, fix it, re-run: finished packages
#  are skipped.
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/chroot.sh $(basename "$0")"; exit 1; }
LFS=""
STAGE=ch8
source /sources/ft_linux/scripts/lib.sh
need_root
check_login

GCC_VER=$(ver 'gcc-[0-9]*.tar.*')

# ------------------------------------------------------------------ 8.3-8.5 ---
# Linux man pages for syscalls and C functions (man 2 open, man 3 printf).
man_pages() {
    rm -v man3/crypt*
    make prefix=/usr install
}

# iana-etc: /etc/services and /etc/protocols (names of network ports and protocols)
iana_etc() {
    cp -v services protocols /etc       # names of network ports/protocols
}

# The C library, for real this time: every program on the final system
# will be linked against this build.
glibc_f() {
    patch -Np1 -i "$(patchfile 'glibc-*-fhs-1.patch')"
    mkdir -v build && cd build
    echo "rootsbindir=/usr/sbin" > configparms
    ../configure --prefix=/usr --disable-werror --enable-kernel=4.19 \
        --enable-stack-protector=strong --disable-nscd libc_cv_slibdir=/usr/lib
    make
    tests make check
    touch /etc/ld.so.conf
    sed '/test-installation/s@$(PERL)@echo not running@' -i ../Makefile
    make install
    sed '/RTLDLIST=/s@/usr@@g' -i /usr/bin/ldd

    # Locales (language settings). A small set; add more with localedef.
    mkdir -pv /usr/lib/locale
    localedef -i C     -f UTF-8      C.UTF-8
    localedef -i en_US -f ISO-8859-1 en_US
    localedef -i en_US -f UTF-8      en_US.UTF-8
    localedef -i fr_FR -f UTF-8      fr_FR.UTF-8

    # Name Service Switch: where to look up users, hosts...
    cat > /etc/nsswitch.conf <<"EOF"
passwd: files
group: files
shadow: files

hosts: files dns
networks: files

protocols: files
services: files
ethers: files
rpc: files
EOF

    # Time zone data
    mkdir tz && tar -xf "$(src 'tzdata[0-9]*.tar.*')" -C tz && cd tz
    local ZONEINFO=/usr/share/zoneinfo tz
    mkdir -pv $ZONEINFO/{posix,right}
    for tz in etcetera southamerica northamerica europe africa antarctica \
              asia australasia backward; do
        zic -L /dev/null   -d $ZONEINFO       ${tz}
        zic -L /dev/null   -d $ZONEINFO/posix ${tz}
        zic -L leapseconds -d $ZONEINFO/right ${tz}
    done
    cp -v zone.tab zone1970.tab iso3166.tab $ZONEINFO
    zic -d $ZONEINFO -p America/New_York
    ln -sfv "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime

    # Dynamic loader search path
    cat > /etc/ld.so.conf <<"EOF"
/usr/local/lib
/opt/lib
include /etc/ld.so.conf.d/*.conf
EOF
    mkdir -pv /etc/ld.so.conf.d
}

# ------------------------------------------------------- 8.6-8.11 compression ---
# zlib: the deflate compression library (gzip format) used by dozens of packages.
zlib_f() {
    ./configure --prefix=/usr
    make
    tests make check
    make install
    rm -fv /usr/lib/libz.a
}

# bzip2 ships no configure script: its Makefiles are patched by hand.
bzip2_f() {
    patch -Np1 -i "$(patchfile 'bzip2-*-install_docs-1.patch')"
    sed -i 's@\(ln -s -f \)$(PREFIX)/bin/@\1@' Makefile
    sed -i "s@(PREFIX)/man@(PREFIX)/share/man@g" Makefile
    make -f Makefile-libbz2_so
    make clean
    make
    make PREFIX=/usr install
    cp -av libbz2.so.* /usr/lib
    ln -sfv "$(basename "$(ls libbz2.so.1.0.* | sort | tail -n1)")" /usr/lib/libbz2.so
    cp -v bzip2-shared /usr/bin/bzip2
    for i in /usr/bin/{bzcat,bunzip2}; do ln -sfv bzip2 "$i"; done
    rm -fv /usr/lib/libbz2.a
}

# xz: .xz compression (most LFS tarballs use it)
xz_f() {
    ./configure --prefix=/usr --disable-static
    make
    tests make check
    make install
}

# lz4: very fast compression
lz4_f() {
    make BUILD_STATIC=no PREFIX=/usr
    make BUILD_STATIC=no PREFIX=/usr install
}

# zstd: modern fast compression (.zst)
zstd_f() {
    make prefix=/usr
    make prefix=/usr install
    rm -v /usr/lib/libzstd.a
}

# file: the `file` command, guesses what kind of file something is
file_f() {
    ./configure --prefix=/usr
    make
    make install
}

# ------------------------------------------------------------ 8.12-8.19 -------
# readline: line editing + history for bash, bc, python...
readline_f() {
    sed -i '/MV.*old/d' Makefile.in
    sed -i '/{OLDSUFF}/c:' support/shlib-install
    sed -i 's/-Wl,-rpath,[^ ]*//' support/shobj-conf
    ./configure --prefix=/usr --disable-static --with-curses
    make SHLIB_LIBS="-lncursesw"
    make SHLIB_LIBS="-lncursesw" install
}

# m4: macro processor (text substitution); autoconf and bison need it
m4_f() {
    ./configure --prefix=/usr
    make
    make install
}

# bc: calculator language; the kernel build uses it to compute constants.
bc_f() {
    CC=gcc ./configure --prefix=/usr -G -O3 -r
    make
    make install
}

# flex: lexical analyser generator (the "lex" of GNU).
flex_f() {
    ./configure --prefix=/usr --disable-static
    make
    make install
    ln -sv flex   /usr/bin/lex
    ln -sv flex.1 /usr/share/man/man1/lex.1
}

# Tcl -> Expect -> DejaGNU: the trio used to run GCC/Binutils test suites.
tcl_f() {
    local SRCDIR d n
    SRCDIR=$(pwd)
    cd unix
    ./configure --prefix=/usr --mandir=/usr/share/man --disable-rpath
    make
    # tclConfig.sh must point to the installed files, not the build dir
    sed -e "s|$SRCDIR/unix|/usr/lib|" -e "s|$SRCDIR|/usr/include|" -i tclConfig.sh
    for d in pkgs/tdbc[0-9]* pkgs/itcl[0-9]*; do
        n=$(basename "$d")
        [ -f "$d/${n%%[0-9]*}Config.sh" ] || continue
        sed -e "s|$SRCDIR/unix/pkgs/$n|/usr/lib/$n|" \
            -e "s|$SRCDIR/pkgs/$n/generic|/usr/include|" \
            -e "s|$SRCDIR/pkgs/$n/library|/usr/lib/tcl8.6|" \
            -e "s|$SRCDIR/pkgs/$n|/usr/include|" \
            -i "$d/${n%%[0-9]*}Config.sh"
    done
    make install
    chmod -v u+w /usr/lib/libtcl8.6.so
    make install-private-headers
    ln -sfv tclsh8.6 /usr/bin/tclsh
    mv /usr/share/man/man3/{Thread,Tcl_Thread}.3
}

# expect: scripts interactive programs; test suites use it
expect_f() {
    python3 -c 'from pty import spawn; spawn(["echo", "ok"])'   # needs working PTYs
    patch -Np1 -i "$(patchfile 'expect-*-gcc14-1.patch')"
    ./configure --prefix=/usr --with-tcl=/usr/lib --enable-shared --disable-rpath \
        --mandir=/usr/share/man --with-tclinclude=/usr/include
    make
    make install
    local v; v=$(ver 'expect[0-9]*.tar.*')
    ln -svf "expect$v/libexpect$v.so" /usr/lib
}

# dejagnu: test framework used by the GCC and binutils test suites
dejagnu_f() {
    mkdir -v build && cd build
    ../configure --prefix=/usr
    make install
}

# pkgconf: answers "which flags do I need to link library X?" for configure.
pkgconf_f() {
    ./configure --prefix=/usr --disable-static
    make
    make install
    ln -sv pkgconf   /usr/bin/pkg-config
    ln -sv pkgconf.1 /usr/share/man/man1/pkg-config.1
}

# ------------------------------------------------- 8.20-8.29 the toolchain ----
# Final assembler + linker of the system.
binutils_f() {
    mkdir -v build && cd build
    ../configure --prefix=/usr --sysconfdir=/etc --enable-gold --enable-ld=default \
        --enable-plugins --enable-shared --disable-werror --enable-64-bit-bfd \
        --enable-new-dtags --with-system-zlib --enable-default-hash-style=gnu
    make tooldir=/usr
    tests make -k check
    make tooldir=/usr install
    rm -fv /usr/lib/lib{bfd,ctf,ctf-nobfd,gprofng,opcodes,sframe}.a
}

# GMP, MPFR, MPC: big-number math libraries GCC needs to fold constants exactly.
gmp_f() {
    # --host=none-linux-gnu: generic code, so the VM still works if the
    # evaluator's machine has an older CPU than the one you build on.
    ./configure --prefix=/usr --enable-cxx --disable-static --host=none-linux-gnu
    make
    tests make check
    make install
}

# mpfr: precise floating-point math library, needed by GCC
mpfr_f() {
    ./configure --prefix=/usr --disable-static --enable-thread-safe
    make
    tests make check
    make install
}

# mpc: complex-number math library, needed by GCC
mpc_f() {
    ./configure --prefix=/usr --disable-static
    make
    make install
}

# attr: extended file attributes (getfattr, setfattr)
attr_f() {
    ./configure --prefix=/usr --disable-static --sysconfdir=/etc
    make
    make install
}

# acl: access control lists, finer permissions than rwx (getfacl, setfacl)
acl_f() {
    ./configure --prefix=/usr --disable-static
    make
    make install
}

# libcap: capabilities, give a program only part of root's powers
libcap_f() {
    sed -i '/install -m.*STA/d' libcap/Makefile
    make prefix=/usr lib=lib
    make prefix=/usr lib=lib install
}

# libxcrypt: password hashing library, used by shadow (login, passwd)
libxcrypt_f() {
    ./configure --prefix=/usr --enable-hashes=strong,glibc --enable-obsolete-api=no \
        --disable-static --disable-failure-tokens
    make
    make install
}

# Shadow: passwd/useradd/login, with hashes kept apart in /etc/shadow.
shadow_f() {
    sed -i 's/groups$(EXEEXT) //' src/Makefile.in
    find man -name Makefile.in -exec sed -i 's/groups\.1 / /'   {} \;
    find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
    find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
    sed -e 's:#ENCRYPT_METHOD DES:ENCRYPT_METHOD YESCRYPT:' \
        -e 's:/var/spool/mail:/var/mail:' \
        -e '/PATH=/{s@/sbin:@@;s@/bin:@@}' \
        -i etc/login.defs
    touch /usr/bin/passwd
    ./configure --sysconfdir=/etc --disable-static --with-{b,yes}crypt \
        --without-libbsd --with-group-name-max-length=32
    make
    make exec_prefix=/usr install
    make -C man install-man
    pwconv          # move password hashes to /etc/shadow
    grpconv
    mkdir -p /etc/default
    useradd -D --gid 999
    sed -i '/MAIL/s/yes/no/' /etc/default/useradd
}

# The final GCC. After this, the system can compile anything by itself.
gcc_f() {
    case $(uname -m) in
        x86_64) sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64 ;;
    esac
    mkdir -v build && cd build
    ../configure --prefix=/usr LD=ld --enable-languages=c,c++ \
        --enable-default-pie --enable-default-ssp --enable-host-pie \
        --disable-multilib --disable-bootstrap --disable-fixincludes \
        --with-system-zlib
    make
    tests make -k check
    make install
    local tgt; tgt=$(gcc -dumpmachine)
    chown -v -R root:root /usr/lib/gcc/"$tgt"/"$GCC_VER"/include{,-fixed}
    ln -svr /usr/bin/cpp /usr/lib
    ln -sv gcc.1 /usr/share/man/man1/cc.1
    ln -sfv ../../libexec/gcc/"$tgt"/"$GCC_VER"/liblto_plugin.so /usr/lib/bfd-plugins/
    mkdir -pv /usr/share/gdb/auto-load/usr/lib
    mv -v /usr/lib/*gdb.py /usr/share/gdb/auto-load/usr/lib

    # Sanity check of the final toolchain
    echo 'int main(){}' > dummy.c
    cc dummy.c -v -Wl,--verbose &> dummy.log
    readelf -l a.out | grep ': /lib'
    readelf -l a.out | grep -q 'interpreter: /lib' || { echo "FINAL TOOLCHAIN BROKEN"; exit 1; }
    grep -q 'crt1.o succeeded' dummy.log || { echo "FINAL TOOLCHAIN BROKEN (crt1)"; exit 1; }
}

# ------------------------------------------------------------ 8.30-8.47 -------
# ncurses: full-screen terminal UIs (vim, less, top, make menuconfig).
ncurses_f() {
    ./configure --prefix=/usr --mandir=/usr/share/man --with-shared --without-debug \
        --without-normal --with-cxx-shared --enable-pc-files \
        --with-pkg-config-libdir=/usr/lib/pkgconfig
    make
    make DESTDIR="$PWD/dest" install
    local real; real=$(ls dest/usr/lib/libncursesw.so.[0-9]*.[0-9]* | head -n1)
    install -vm755 "$real" /usr/lib
    rm -v "$real"
    sed -e 's/^#if.*XOPEN.*$/#if 1/' -i dest/usr/include/curses.h
    cp -av dest/* /
    for lib in ncurses form panel menu; do
        ln -sfv lib${lib}w.so /usr/lib/lib${lib}.so
        ln -sfv ${lib}w.pc    /usr/lib/pkgconfig/${lib}.pc
    done
    ln -sfv libncursesw.so /usr/lib/libcurses.so
}

# the classic recipe: ./configure && make && make install
simple() {                      # the classic ./configure && make && make install
    ./configure --prefix=/usr "$@"
    make
    make install
}

# sed: edits text automatically, line by line
sed_f()       { simple; }
# psmisc: killall, pstree, fuser
psmisc_f()    { simple; }
# bison: parser generator (the GNU yacc), used to build compilers and tools
bison_f()     { simple; }
# gperf: generates fast lookup tables in C (a build tool)
gperf_f()     { simple; }
# autoconf: generates the ./configure scripts of other packages
autoconf_f()  { simple; }
# automake: generates Makefile templates used with autoconf
automake_f()  { simple; }
# libpipeline: library for running command pipelines, used by man-db
libpipeline_f(){ simple; }
# make: runs build recipes written in Makefiles
make_f()      { simple; }
# patch: applies .patch files (fixes) to source code
patch_f()     { simple; }
# texinfo: tools for GNU documentation (info pages, makeinfo)
texinfo_f()   { simple; }
# diffutils: diff and cmp, show how two files differ
diffutils_f() { simple; }
# gzip: .gz compression
gzip_f()      { simple; }
# expat: XML parser library (Perl XML::Parser, Python...)
expat_f()     { simple --disable-static; }

# gettext: tools and libraries for translating program messages
gettext_f() {
    simple --disable-static
    chmod -v 0755 /usr/lib/preloadable_libintl.so
}

# grep: search text for a pattern
grep_f() {
    sed -i "s/echo/#echo/" src/egrep.sh
    simple
}

# bash: the shell that reads and runs your commands and scripts
bash_f() {
    simple --without-bash-malloc --with-installed-readline bash_cv_strtold_broken=no
}

# libtool: helps packages build shared libraries the same way everywhere
libtool_f() {
    simple
    rm -fv /usr/lib/libltdl.a
}

# gdbm: small key-value database library (used by Perl and Python)
gdbm_f() { simple --disable-static --enable-libgdbm-compat; }

# inetutils: basic network tools: ping, hostname, ftp, telnet...
inetutils_f() {
    sed -i 's/def HAVE_TERMCAP_TGETENT/ 1/' telnet/telnet.c
    ./configure --prefix=/usr --bindir=/usr/bin --localstatedir=/var \
        --disable-logger --disable-whois --disable-rcp --disable-rexec \
        --disable-rlogin --disable-rsh --disable-servers
    make
    make install
    mv -v /usr/{,s}bin/ifconfig
}

# less: pager, shows long text one screen at a time
less_f() { simple --sysconfdir=/etc; }

# Perl: many build systems (openssl, autoconf, texinfo) are Perl scripts.
perl_f() {
    local pv; pv=$(ver 'perl-[0-9]*.tar.*' | cut -d. -f1,2)
    export BUILD_ZLIB=False BUILD_BZIP2=0
    sh Configure -des -D prefix=/usr -D vendorprefix=/usr \
        -D privlib="/usr/lib/perl5/$pv/core_perl"     -D archlib="/usr/lib/perl5/$pv/core_perl" \
        -D sitelib="/usr/lib/perl5/$pv/site_perl"     -D sitearch="/usr/lib/perl5/$pv/site_perl" \
        -D vendorlib="/usr/lib/perl5/$pv/vendor_perl" -D vendorarch="/usr/lib/perl5/$pv/vendor_perl" \
        -D man1dir=/usr/share/man/man1 -D man3dir=/usr/share/man/man3 \
        -D pager="/usr/bin/less -isR" -D useshrplib -D usethreads
    make
    make install
    unset BUILD_ZLIB BUILD_BZIP2
}

# XML::Parser: Perl module for reading XML, needed by intltool
xml_parser_f() {
    perl Makefile.PL
    make
    make install
}

# intltool: translation helper used when building some packages
intltool_f() {
    sed -i 's:\\\${:\\\$\\{:' intltool-update.in
    simple
}

# ------------------------------------------------------------ 8.48-8.57 -------
# OpenSSL: TLS + crypto. Needed by kmod (signatures), the kernel build, wget, curl.
openssl_f() {
    ./config --prefix=/usr --openssldir=/etc/ssl --libdir=lib shared zlib-dynamic
    make
    sed -i '/INSTALL_LIBS/s/libcrypto.a libssl.a//' Makefile
    make MANSUFFIX=ssl install
}

# kmod: modprobe, lsmod, insmod: load and list kernel modules
kmod_f() {
    ./configure --prefix=/usr --sysconfdir=/etc --with-openssl --with-xz \
        --with-zstd --with-zlib --disable-manpages
    make
    make install
    # depmod/insmod/modprobe/... are all the same `kmod` program
    for target in depmod insmod modinfo modprobe rmmod; do
        ln -sfv ../bin/kmod /usr/sbin/$target
        rm -fv /usr/bin/$target
    done
    [ -e /usr/bin/lsmod ] || ln -sfv kmod /usr/bin/lsmod
}

# elfutils (libelf): reads ELF binaries; the kernel build needs it
elfutils_f() {          # only libelf: the kernel build needs it
    ./configure --prefix=/usr --disable-debuginfod --enable-libdebuginfod=dummy
    make
    make -C libelf install
    install -vm644 config/libelf.pc /usr/lib/pkgconfig
    rm -fv /usr/lib/libelf.a
}

# libffi: lets code call C functions chosen at run time (Python needs it)
libffi_f() {
    # x86-64 (generic) instead of "native": the image must run on any x86-64 CPU
    simple --disable-static --with-gcc-arch=x86-64
}

# Python 3: needed by meson (udev build) and many modern packages.
python_f() {
    ./configure --prefix=/usr --enable-shared --with-system-expat
    make
    make install
    cat > /etc/pip.conf <<"EOF"
[global]
root-user-action = ignore
disable-pip-version-check = true
EOF
}

# build and install a Python package from its source folder
pip_pkg() {             # build + install a Python package from its source dir
    pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps "$PWD"
    pip3 install --no-index --find-links dist "$1"
}
# flit-core: Python packaging tool (builds other Python packages)
flit_core_f()  { pip_pkg flit_core; }
# wheel: Python packaging format tool
wheel_f()      { pip_pkg wheel; }
# setuptools: classic Python packaging tool
setuptools_f() { pip_pkg setuptools; }
# meson: modern build system (udev, and later Xorg, use it)
meson_f()      { pip_pkg meson; }
# MarkupSafe: Python library needed by Jinja2
markupsafe_f() { pip_pkg MarkupSafe; }
# Jinja2: Python templating library needed to build udev
jinja2_f()     { pip_pkg Jinja2; }

# ninja: fast build runner used together with meson
ninja_f() {
    python3 configure.py --bootstrap
    install -vm755 ninja /usr/bin/
}

# ------------------------------------------------------------ 8.58-8.82 -------
# coreutils: ls, cp, mv, cat, chmod, date... ~100 basic commands.
coreutils_f() {
    patch -Np1 -i "$(patchfile 'coreutils-*-i18n-*.patch')"
    autoreconf -fiv
    FORCE_UNSAFE_CONFIGURE=1 ./configure --prefix=/usr \
        --enable-no-install-program=kill,uptime
    make
    make install
    mv -v /usr/bin/chroot /usr/sbin
    mv -v /usr/share/man/man1/chroot.1 /usr/share/man/man8/chroot.8
    sed -i 's/"1"/"8"/' /usr/share/man/man8/chroot.8
}

# check: unit-test framework for C programs
check_f() {
    ./configure --prefix=/usr --disable-static
    make
    make install
}

# gawk: GNU awk, a small language for processing text columns
gawk_f() {
    sed -i 's/extras//' Makefile.in
    ./configure --prefix=/usr
    make
    rm -f /usr/bin/gawk-[0-9]*
    make install
    ln -sfv gawk.1 /usr/share/man/man1/awk.1
}

# findutils: find and xargs, search for files
findutils_f() { simple --localstatedir=/var/lib/locate; }

# groff: formats man pages for the screen
groff_f() {
    PAGE=A4 ./configure --prefix=/usr
    make
    make install
}

# GRUB: compiled here, installed onto the disk later by 7-kernel-grub.sh.
grub_f() {
    unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS
    echo depends bli part_gpt > grub-core/extra_deps.lst
    ./configure --prefix=/usr --sysconfdir=/etc --disable-efiemu --disable-werror
    make
    make install
    mkdir -pv /usr/share/bash-completion/completions
    [ -f /etc/bash_completion.d/grub ] && \
        mv -v /etc/bash_completion.d/grub /usr/share/bash-completion/completions
    return 0
}

# iproute2: the `ip` command: interfaces, addresses, routes
iproute2_f() {          # provides `ip` (network configuration)
    sed -i /ARPD/d Makefile
    rm -fv man/man8/arpd.8
    make NETNS_RUN_DIR=/run/netns
    make SBINDIR=/usr/sbin install
}

# kbd: keyboard layouts and console fonts (loadkeys, setfont)
kbd_f() {               # keyboard layouts + console fonts
    patch -Np1 -i "$(patchfile 'kbd-*-backspace-1.patch')"
    sed -i '/RESIZECONS_PROGS=/s/yes/no/' configure
    sed -i 's/resizecons.8 //' docs/man/man8/Makefile.in
    simple --disable-vlock
}

# tar: packs and unpacks .tar archives
tar_f() {
    FORCE_UNSAFE_CONFIGURE=1 ./configure --prefix=/usr
    make
    make install
}

# vim: the text editor (extra points from the evaluator)
vim_f() {
    echo '#define SYS_VIMRC_FILE "/etc/vimrc"' >> src/feature.h
    ./configure --prefix=/usr
    make
    make install
    ln -sfv vim /usr/bin/vi
    for L in /usr/share/man/{,*/}man1/vim.1; do
        ln -sfv vim.1 "$(dirname "$L")/vi.1"
    done
    cat > /etc/vimrc <<"EOF"
source $VIMRUNTIME/defaults.vim
let skip_defaults_vim=1
set nocompatible
set backspace=2
set mouse=
syntax on
if (&term == "xterm") || (&term == "putty")
  set background=dark
endif
EOF
}

# udev: creates /dev entries and LOADS KERNEL MODULES when hardware appears.
# LFS builds it from the systemd sources (only the udev parts) + udev-lfs rules.
udev_f() {
    sed -e 's/GROUP="render"/GROUP="video"/' -e 's/GROUP="sgx", //' \
        -i rules.d/50-udev-default.rules.in
    sed -i '/systemd-sysctl/s/^/#/' rules.d/99-systemd.rules.in
    sed -e '/NETWORK_DIRS/s/systemd/udev/' -i src/libsystemd/sd-network/network-util.h
    mkdir -p build && cd build
    meson setup .. --prefix=/usr --buildtype=release -D mode=release \
        -D dev-kvm-mode=0660 -D link-udev-shared=false -D logind=false -D vconsole=false
    local udev_helpers
    udev_helpers=$(grep "'name' :" ../src/udev/meson.build | \
                   awk '{print $3}' | tr -d ",'" | grep -v 'udevadm')
    # shellcheck disable=SC2046,SC2086
    ninja udevadm systemd-hwdb \
        $(ninja -n | grep -Eo '(src/(lib)?udev|rules.d|hwdb.d)/[^ ]*') \
        $(realpath libudev.so --relative-to .) $udev_helpers
    install -vm755 -d {/usr/lib,/etc}/udev/{hwdb.d,rules.d,network}
    install -vm755 -d /usr/{lib,share}/pkgconfig
    install -vm755 udevadm                    /usr/bin/
    install -vm755 systemd-hwdb               /usr/bin/udev-hwdb
    ln      -svfn  ../bin/udevadm             /usr/sbin/udevd
    cp      -av    libudev.so{,*[0-9]}        /usr/lib/
    install -vm644 ../src/libudev/libudev.h   /usr/include/
    install -vm644 src/libudev/*.pc           /usr/lib/pkgconfig/
    install -vm644 src/udev/*.pc              /usr/share/pkgconfig/
    install -vm644 ../src/udev/udev.conf      /etc/udev/
    install -vm644 rules.d/* ../rules.d/README /usr/lib/udev/rules.d/
    install -vm644 $(find ../rules.d/*.rules -not -name '*power-switch*') /usr/lib/udev/rules.d/
    install -vm644 hwdb.d/* ../hwdb.d/{*.hwdb,README} /usr/lib/udev/hwdb.d/
    # shellcheck disable=SC2086
    install -vm755 $udev_helpers              /usr/lib/udev
    install -vm644 ../network/99-default.link /usr/lib/udev/network

    tar -xvf "$(src 'udev-lfs-[0-9]*.tar.*')"
    make -f udev-lfs-*/Makefile.lfs install

    udev-hwdb update
}

# man-db: the `man` command
man_db_f() {
    ./configure --prefix=/usr --sysconfdir=/etc --disable-setuid \
        --enable-cache-owner=bin --with-browser=/usr/bin/lynx \
        --with-vgrind=/usr/bin/vgrind --with-grap=/usr/bin/grap \
        --with-systemdtmpfilesdir= --with-systemdsystemunitdir=
    make
    make install
}

# procps-ng: ps, top, free, kill, uptime
procps_f() { simple --disable-static --disable-kill; }   # ps, top, free...

# util-linux: system tools: mount, fdisk, lsblk, dmesg, agetty...
util_linux_f() {        # mount, fdisk, agetty, blkid, swapon...
    ./configure --bindir=/usr/bin --libdir=/usr/lib --runstatedir=/run \
        --sbindir=/usr/sbin --disable-chfn-chsh --disable-login --disable-nologin \
        --disable-su --disable-setpriv --disable-runuser --disable-pylibmount \
        --disable-liblastlog2 --disable-static --without-python --without-systemd \
        --without-systemdsystemunitdir ADJTIME_PATH=/var/lib/hwclock/adjtime
    make
    make install
}

# e2fsprogs: ext2/3/4 tools: mkfs.ext4, fsck, tune2fs
e2fsprogs_f() {         # mkfs.ext4, e2fsck...
    mkdir -v build && cd build
    ../configure --prefix=/usr --sysconfdir=/etc --enable-elf-shlibs \
        --disable-libblkid --disable-libuuid --disable-uuidd --disable-fsck
    make
    make install
    rm -fv /usr/lib/{libcom_err,libe2p,libext2fs,libss}.a
    gunzip -fv /usr/share/info/libext2fs.info.gz
    install-info --dir-file=/usr/share/info/dir /usr/share/info/libext2fs.info
}

# sysklogd: system logger, writes /var/log/messages
sysklogd_f() {          # system logger -> /var/log/*.log
    ./configure --prefix=/usr --sysconfdir=/etc --runstatedir=/run --without-logger
    make
    make install
    cat > /etc/syslog.conf <<"EOF"
# Begin /etc/syslog.conf

auth,authpriv.* -/var/log/auth.log
*.*;auth,authpriv.none -/var/log/sys.log
daemon.* -/var/log/daemon.log
kern.* -/var/log/kern.log
mail.* -/var/log/mail.log
user.* -/var/log/user.log
*.emerg *

# Do not open any internet ports.
secure_mode 2

# End /etc/syslog.conf
EOF
}

# sysvinit: init (process 1), runlevels, shutdown, halt
sysvinit_f() {          # /sbin/init = process #1
    patch -Np1 -i "$(patchfile 'sysvinit-*-consolidated-1.patch')"
    make
    make install
}

# 8.84 — remove leftovers of the temporary toolchain
cleanup_f() {
    find /usr/lib /usr/libexec -name \*.la -delete
    find /usr -depth -name "$(uname -m)-lfs-linux-gnu*" | xargs rm -rf
}

# ============================================================== build order ===
info "Chapter 8 — the final system"
build man-pages   'man-pages-[0-9]*.tar.*'   man_pages
build iana-etc    'iana-etc-[0-9]*.tar.*'    iana_etc
build glibc       'glibc-[0-9]*.tar.*'       glibc_f
build zlib        'zlib-[0-9]*.tar.*'        zlib_f
build bzip2       'bzip2-[0-9]*.tar.*'       bzip2_f
build xz          'xz-[0-9]*.tar.*'          xz_f
build lz4         'lz4-[0-9]*.tar.*'         lz4_f
build zstd        'zstd-[0-9]*.tar.*'        zstd_f
build file        'file-[0-9]*.tar.*'        file_f
build readline    'readline-[0-9]*.tar.*'    readline_f
build m4          'm4-[0-9]*.tar.*'          m4_f
build bc          'bc-[0-9]*.tar.*'          bc_f
build flex        'flex-[0-9]*.tar.*'        flex_f
build tcl         'tcl*-src.tar.*'           tcl_f
build expect      'expect[0-9]*.tar.*'       expect_f
build dejagnu     'dejagnu-[0-9]*.tar.*'     dejagnu_f
build pkgconf     'pkgconf-[0-9]*.tar.*'     pkgconf_f
build binutils    'binutils-[0-9]*.tar.*'    binutils_f
build gmp         'gmp-[0-9]*.tar.*'         gmp_f
build mpfr        'mpfr-[0-9]*.tar.*'        mpfr_f
build mpc         'mpc-[0-9]*.tar.*'         mpc_f
build attr        'attr-[0-9]*.tar.*'        attr_f
build acl         'acl-[0-9]*.tar.*'         acl_f
build libcap      'libcap-[0-9]*.tar.*'      libcap_f
build libxcrypt   'libxcrypt-[0-9]*.tar.*'   libxcrypt_f
build shadow      'shadow-[0-9]*.tar.*'      shadow_f
build gcc         'gcc-[0-9]*.tar.*'         gcc_f
build ncurses     'ncurses-[0-9]*.tar.*'     ncurses_f
build sed         'sed-[0-9]*.tar.*'         sed_f
build psmisc      'psmisc-[0-9]*.tar.*'      psmisc_f
build gettext     'gettext-[0-9]*.tar.*'     gettext_f
build bison       'bison-[0-9]*.tar.*'       bison_f
build grep        'grep-[0-9]*.tar.*'        grep_f
build bash        'bash-[0-9]*.tar.*'        bash_f
build libtool     'libtool-[0-9]*.tar.*'     libtool_f
build gdbm        'gdbm-[0-9]*.tar.*'        gdbm_f
build gperf       'gperf-[0-9]*.tar.*'       gperf_f
build expat       'expat-[0-9]*.tar.*'       expat_f
build inetutils   'inetutils-[0-9]*.tar.*'   inetutils_f
build less        'less-[0-9]*.tar.*'        less_f
build perl        'perl-[0-9]*.tar.*'        perl_f
build xml-parser  'XML-Parser-[0-9]*.tar.*'  xml_parser_f
build intltool    'intltool-[0-9]*.tar.*'    intltool_f
build autoconf    'autoconf-[0-9]*.tar.*'    autoconf_f
build automake    'automake-[0-9]*.tar.*'    automake_f
build openssl     'openssl-[0-9]*.tar.*'     openssl_f
build kmod        'kmod-[0-9]*.tar.*'        kmod_f
build elfutils    'elfutils-[0-9]*.tar.*'    elfutils_f
build libffi      'libffi-[0-9]*.tar.*'      libffi_f
build python      'Python-[0-9]*.tar.xz'     python_f
build flit-core   'flit_core-[0-9]*.tar.*'   flit_core_f
build wheel       'wheel-[0-9]*.tar.*'       wheel_f
build setuptools  'setuptools-[0-9]*.tar.*'  setuptools_f
build ninja       'ninja-[0-9]*.tar.*'       ninja_f
build meson       'meson-[0-9]*.tar.*'       meson_f
build coreutils   'coreutils-[0-9]*.tar.*'   coreutils_f
build check       'check-[0-9]*.tar.*'       check_f
build diffutils   'diffutils-[0-9]*.tar.*'   diffutils_f
build gawk        'gawk-[0-9]*.tar.*'        gawk_f
build findutils   'findutils-[0-9]*.tar.*'   findutils_f
build groff       'groff-[0-9]*.tar.*'       groff_f
build grub        'grub-[0-9]*.tar.*'        grub_f
build gzip        'gzip-[0-9]*.tar.*'        gzip_f
build iproute2    'iproute2-[0-9]*.tar.*'    iproute2_f
build kbd         'kbd-[0-9]*.tar.*'         kbd_f
build libpipeline 'libpipeline-[0-9]*.tar.*' libpipeline_f
build make        'make-[0-9]*.tar.*'        make_f
build patch       'patch-[0-9]*.tar.*'       patch_f
build tar         'tar-[0-9]*.tar.*'         tar_f
build texinfo     'texinfo-[0-9]*.tar.*'     texinfo_f
build vim         'vim-[0-9]*.tar.*'         vim_f
build markupsafe  'markupsafe-[0-9]*.tar.*'  markupsafe_f
build jinja2      'jinja2-[0-9]*.tar.*'      jinja2_f
build udev        'systemd-[0-9]*.tar.*'     udev_f
build man-db      'man-db-[0-9]*.tar.*'      man_db_f
build procps-ng   'procps-ng-[0-9]*.tar.*'   procps_f
build util-linux  'util-linux-[0-9]*.tar.*'  util_linux_f
build e2fsprogs   'e2fsprogs-[0-9]*.tar.*'   e2fsprogs_f
build sysklogd    'sysklogd-[0-9]*.tar.*'    sysklogd_f
build sysvinit    'sysvinit-[0-9]*.tar.*'    sysvinit_f
step  cleanup     cleanup_f

ok "Chapter 8 done. Next: sudo ./scripts/chroot.sh 6-configure.sh"
