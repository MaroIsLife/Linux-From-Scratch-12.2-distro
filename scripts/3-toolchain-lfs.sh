#!/bin/bash
# =============================================================================
#  LFS ch. 5 (cross-toolchain) + ch. 6 (temporary tools)
#  Runs as user `lfs`. Do NOT run directly: use sudo ./scripts/3-toolchain.sh
#
#  Idea: the host's compiler builds a CROSS compiler ($LFS_TGT-gcc) in
#  $LFS/tools. That cross compiler builds glibc and basic tools INTO $LFS,
#  so nothing in the new system depends on the host's libraries.
# =============================================================================
[ "$(id -un)" = lfs ] || { echo "run via sudo ./scripts/3-toolchain.sh"; exit 1; }
[ -n "$LFS" ] || { echo "LFS is not set"; exit 1; }

# Environment from LFS ch. 4.4
set +h                                  # no hash: always find freshly built tools
umask 022
LC_ALL=POSIX
LFS_TGT=$(uname -m)-lfs-linux-gnu       # e.g. x86_64-lfs-linux-gnu
PATH=/usr/bin
[ -L /bin ] || PATH=/bin:$PATH
PATH=$LFS/tools/bin:$PATH               # our cross-tools win over the host's
CONFIG_SITE=$LFS/usr/share/config.site
MAKEFLAGS=-j$(nproc)
export LFS LC_ALL LFS_TGT PATH CONFIG_SITE MAKEFLAGS

STAGE=ch5
source "$LFS/sources/ft_linux/scripts/lib.sh"

GLIBC_VER=$(ver 'glibc-[0-9]*.tar.*')
GCC_VER=$(ver 'gcc-[0-9]*.tar.*')

# GCC needs GMP, MPFR and MPC: unpack them inside the GCC tree.
gcc_deps() {
    tar -xf "$(src 'mpfr-[0-9]*.tar.*')" && mv mpfr-[0-9]* mpfr
    tar -xf "$(src 'gmp-[0-9]*.tar.*')"  && mv gmp-[0-9]*  gmp
    tar -xf "$(src 'mpc-[0-9]*.tar.*')"  && mv mpc-[0-9]*  mpc
    case $(uname -m) in
        x86_64) sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64 ;;
    esac
}

# ---------------------------------------------------------------- chapter 5 ---

# 5.2 Binutils pass 1: assembler (as) + linker (ld) for the target
binutils_p1() {
    mkdir -v build && cd build
    ../configure --prefix="$LFS/tools" --with-sysroot="$LFS" --target="$LFS_TGT" \
        --disable-nls --enable-gprofng=no --disable-werror \
        --enable-new-dtags --enable-default-hash-style=gnu
    make
    make install
}

# 5.3 GCC pass 1: a C/C++ cross compiler, without a C library yet
gcc_p1() {
    gcc_deps
    mkdir -v build && cd build
    ../configure --target="$LFS_TGT" --prefix="$LFS/tools" \
        --with-glibc-version="$GLIBC_VER" --with-sysroot="$LFS" \
        --with-newlib --without-headers \
        --enable-default-pie --enable-default-ssp \
        --disable-nls --disable-shared --disable-multilib --disable-threads \
        --disable-libatomic --disable-libgomp --disable-libquadmath \
        --disable-libssp --disable-libvtv --disable-libstdcxx \
        --enable-languages=c,c++
    make
    make install
    cd ..
    cat gcc/limitx.h gcc/glimits.h gcc/limity.h > \
        "$(dirname "$("$LFS_TGT-gcc" -print-libgcc-file-name)")/include/limits.h"
}

# 5.4 Linux API headers: tell glibc how to talk to the kernel
linux_headers() {
    make mrproper
    make headers
    find usr/include -type f ! -name '*.h' -delete
    cp -rv usr/include "$LFS/usr"
}

# 5.5 Glibc: the C library, built with the cross compiler
glibc_cross() {
    case $(uname -m) in
        i?86)   ln -sfv ld-linux.so.2 "$LFS/lib/ld-lsb.so.3" ;;
        x86_64) ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64"
                ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64/ld-lsb-x86-64.so.3" ;;
    esac
    patch -Np1 -i "$(patchfile 'glibc-*-fhs-1.patch')"
    mkdir -v build && cd build
    echo "rootsbindir=/usr/sbin" > configparms
    ../configure --prefix=/usr --host="$LFS_TGT" --build="$(../scripts/config.guess)" \
        --enable-kernel=4.19 --with-headers="$LFS/usr/include" \
        --disable-nscd libc_cv_slibdir=/usr/lib
    make
    make DESTDIR="$LFS" install
    sed '/RTLDLIST=/s@/usr@@g' -i "$LFS/usr/bin/ldd"

    # Sanity check: a program built by the cross compiler must use OUR loader
    echo 'int main(){}' | "$LFS_TGT-gcc" -xc -
    readelf -l a.out | grep ld-linux
    readelf -l a.out | grep -q '/lib.*/ld-linux' || { echo "TOOLCHAIN BROKEN"; exit 1; }
    rm -v a.out
}

# 5.6 Libstdc++ (the C++ standard library), part of the GCC sources
libstdcxx() {
    mkdir -v build && cd build
    ../libstdc++-v3/configure --host="$LFS_TGT" --build="$(../config.guess)" \
        --prefix=/usr --disable-multilib --disable-nls --disable-libstdcxx-pch \
        --with-gxx-include-dir="/tools/$LFS_TGT/include/c++/$GCC_VER"
    make
    make DESTDIR="$LFS" install
    rm -fv "$LFS"/usr/lib/lib{stdc++{,exp,fs},supc++}.la
}

info "Chapter 5 — cross-toolchain"
build binutils-pass1 'binutils-[0-9]*.tar.*' binutils_p1
build gcc-pass1      'gcc-[0-9]*.tar.*'      gcc_p1
build linux-headers  'linux-[0-9]*.tar.*'    linux_headers
build glibc          'glibc-[0-9]*.tar.*'    glibc_cross
build libstdc++      'gcc-[0-9]*.tar.*'      libstdcxx

# ---------------------------------------------------------------- chapter 6 ---
STAGE=ch6
info "Chapter 6 — temporary tools (cross-compiled into $LFS)"

# m4: macro processor (text substitution); autoconf and bison need it (temporary version)
m4_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# ncurses: library for full-screen text programs (vim, less, htop) (temporary version)
ncurses_t() {
    sed -i s/mawk// configure
    mkdir build
    pushd build
        ../configure AWK=gawk
        make -C include
        make -C progs tic
    popd
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./config.guess)" \
        --mandir=/usr/share/man --with-manpage-format=normal --with-shared \
        --without-normal --with-cxx-shared --without-debug --without-ada \
        --disable-stripping AWK=gawk
    make
    make DESTDIR="$LFS" TIC_PATH="$(pwd)/build/progs/tic" install
    ln -sv libncursesw.so "$LFS/usr/lib/libncurses.so"
    sed -e 's/^#if.*XOPEN.*$/#if 1/' -i "$LFS/usr/include/curses.h"
}

# bash: the shell that reads and runs your commands and scripts (temporary version)
bash_t() {
    ./configure --prefix=/usr --build="$(sh support/config.guess)" --host="$LFS_TGT" \
        --without-bash-malloc bash_cv_strtold_broken=no
    make
    make DESTDIR="$LFS" install
    ln -sv bash "$LFS/bin/sh"
}

# coreutils: the basic commands: ls, cp, mv, rm, cat, chmod, mkdir... (temporary version)
coreutils_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)" \
        --enable-install-program=hostname --enable-no-install-program=kill,uptime
    make
    make DESTDIR="$LFS" install
    mv -v "$LFS/usr/bin/chroot" "$LFS/usr/sbin"
    mkdir -pv "$LFS/usr/share/man/man8"
    mv -v "$LFS/usr/share/man/man1/chroot.1" "$LFS/usr/share/man/man8/chroot.8"
    sed -i 's/"1"/"8"/' "$LFS/usr/share/man/man8/chroot.8"
}

# diffutils: diff and cmp, show how two files differ (temporary version)
diffutils_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# file: the `file` command, guesses what kind of file something is (temporary version)
file_t() {
    mkdir build
    pushd build
        ../configure --disable-bzlib --disable-libseccomp --disable-xzlib --disable-zlib
        make
    popd
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./config.guess)"
    make FILE_COMPILE="$(pwd)/build/src/file"
    make DESTDIR="$LFS" install
    rm -v "$LFS/usr/lib/libmagic.la"
}

# findutils: find and xargs, search for files (temporary version)
findutils_t() {
    ./configure --prefix=/usr --localstatedir=/var/lib/locate \
        --host="$LFS_TGT" --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# gawk: GNU awk, a small language for processing text columns (temporary version)
gawk_t() {
    sed -i 's/extras//' Makefile.in
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# grep: search text for a pattern (temporary version)
grep_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# gzip: .gz compression (temporary version)
gzip_t() {
    ./configure --prefix=/usr --host="$LFS_TGT"
    make
    make DESTDIR="$LFS" install
}

# make: runs build recipes written in Makefiles (temporary version)
make_t() {
    ./configure --prefix=/usr --without-guile --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# patch: applies .patch files (fixes) to source code (temporary version)
patch_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# sed: edits text automatically, line by line (temporary version)
sed_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# tar: packs and unpacks .tar archives (temporary version)
tar_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
    make
    make DESTDIR="$LFS" install
}

# xz: .xz compression (most LFS tarballs use it) (temporary version)
xz_t() {
    ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)" \
        --disable-static
    make
    make DESTDIR="$LFS" install
    rm -v "$LFS/usr/lib/liblzma.la"
}

# binutils pass 2: assembler and linker again, now built to run inside the new system
binutils_p2() {
    sed '6009s/$add_dir//' -i ltmain.sh
    mkdir -v build && cd build
    ../configure --prefix=/usr --build="$(../config.guess)" --host="$LFS_TGT" \
        --disable-nls --enable-shared --enable-gprofng=no --disable-werror \
        --enable-64-bit-bfd --enable-new-dtags --enable-default-hash-style=gnu
    make
    make DESTDIR="$LFS" install
    rm -fv "$LFS"/usr/lib/lib{bfd,ctf,ctf-nobfd,opcodes,sframe}.{a,la}
}

# gcc pass 2: full C/C++ compiler, now built to run inside the new system
gcc_p2() {
    gcc_deps
    sed '/thread_header =/s/@.*@/gthr-posix.h/' \
        -i libgcc/Makefile.in libstdc++-v3/include/Makefile.in
    mkdir -v build && cd build
    ../configure --build="$(../config.guess)" --host="$LFS_TGT" --target="$LFS_TGT" \
        LDFLAGS_FOR_TARGET="-L$PWD/$LFS_TGT/libgcc" \
        --prefix=/usr --with-build-sysroot="$LFS" \
        --enable-default-pie --enable-default-ssp --disable-nls --disable-multilib \
        --disable-libatomic --disable-libgomp --disable-libquadmath \
        --disable-libsanitizer --disable-libssp --disable-libvtv \
        --enable-languages=c,c++
    make
    make DESTDIR="$LFS" install
    ln -sv gcc "$LFS/usr/bin/cc"
}

build m4             'm4-[0-9]*.tar.*'        m4_t
build ncurses        'ncurses-[0-9]*.tar.*'   ncurses_t
build bash           'bash-[0-9]*.tar.*'      bash_t
build coreutils      'coreutils-[0-9]*.tar.*' coreutils_t
build diffutils      'diffutils-[0-9]*.tar.*' diffutils_t
build file           'file-[0-9]*.tar.*'      file_t
build findutils      'findutils-[0-9]*.tar.*' findutils_t
build gawk           'gawk-[0-9]*.tar.*'      gawk_t
build grep           'grep-[0-9]*.tar.*'      grep_t
build gzip           'gzip-[0-9]*.tar.*'      gzip_t
build make           'make-[0-9]*.tar.*'      make_t
build patch          'patch-[0-9]*.tar.*'     patch_t
build sed            'sed-[0-9]*.tar.*'       sed_t
build tar            'tar-[0-9]*.tar.*'       tar_t
build xz             'xz-[0-9]*.tar.*'        xz_t
build binutils-pass2 'binutils-[0-9]*.tar.*'  binutils_p2
build gcc-pass2      'gcc-[0-9]*.tar.*'       gcc_p2

ok "Chapters 5 and 6 done"
