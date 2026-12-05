#!/bin/bash
# =============================================================================
#  Step 9 — self-test, run ON THE BOOTED DISTRO (not in the chroot).
#
#    /sources/ft_linux/scripts/9-verify.sh            # all the rules
#    /sources/ft_linux/scripts/9-verify.sh --screen   # + rehearse the screen build
#
#  Walks through every rule of the subject and prints PASS / FAIL / WARN,
#  so you see problems before the evaluator does. It changes nothing.
# =============================================================================
source "$(dirname "$0")/../config.sh"

pass=0; fail=0; warn=0
G=$'\e[1;32m'; R=$'\e[1;31m'; Y=$'\e[1;33m'; B=$'\e[1;34m'; N=$'\e[0m'

# check "<description>" <command...>  -> PASS if the command succeeds
check() {
    local what="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf "  ${G}PASS${N}  %s\n" "$what"; pass=$((pass + 1))
    else
        printf "  ${R}FAIL${N}  %s\n" "$what"; fail=$((fail + 1))
    fi
}
# soft "<description>" <command...>   -> WARN instead of FAIL
soft() {
    local what="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf "  ${G}PASS${N}  %s\n" "$what"; pass=$((pass + 1))
    else
        printf "  ${Y}WARN${N}  %s\n" "$what"; warn=$((warn + 1))
    fi
}
# print a blue section title
section() { echo; echo "${B}$*${N}"; }

KREL=$(uname -r)
KVER=${KREL%%-*}

if [ -d /mnt/lfs/sources ] || ! [ -f /etc/lfs-release ]; then
    echo "${Y}This looks like the host or the chroot. Run it on the booted distro.${N}"
fi

section "Kernel"
echo "        uname -r = $KREL"
check "version >= 4.0"                       test "${KVER%%.*}" -ge 4
check "version contains the login ($LOGIN)"  test "$KREL" = "$KVER-$LOGIN"
check "sources in /usr/src/kernel-$KVER"     test -f "/usr/src/kernel-$KVER/Makefile"
check "also reachable as /usr/src/linux-$KVER (scale)" test -f "/usr/src/linux-$KVER/Makefile"
check "boot log says 'Linux version $KREL'"  sh -c "dmesg | grep -q 'Linux version $KREL'"
check "/boot/vmlinuz-$KVER-$LOGIN exists"    test -f "/boot/vmlinuz-$KVER-$LOGIN"
check "grub.cfg boots that file"             grep -q "vmlinuz-$KVER-$LOGIN" /boot/grub/grub.cfg

section "Partitions"
check "/ is mounted"                         mountpoint -q /
check "/boot is a separate partition"        mountpoint -q /boot
check "a swap partition is active"           sh -c "swapon --show --noheadings | grep -q partition"

section "Identity"
echo "        hostname = $(hostname)"
check "hostname is $LOGIN"                   test "$(hostname)" = "$LOGIN"

section "Init system and module loader"
check "PID 1 is SysVinit"                    sh -c "readlink -f /proc/1/exe | grep -q init"
check "default runlevel 3 in /etc/inittab"   grep -q '^id:3:initdefault' /etc/inittab
check "udevd is running"                     pidof udevd
check "kmod tools present (lsmod/modprobe)"  sh -c "command -v lsmod && command -v modprobe"
check "modules installed for this kernel"    test -d "/lib/modules/$KREL/kernel"
soft  "at least one module loaded"           sh -c "[ \$(lsmod | wc -l) -gt 1 ]"

section "Filesystem hierarchy"
for d in bin boot dev etc home lib mnt opt proc root run sbin srv sys tmp usr var; do
    check "/$d"                              test -d "/$d"
done

section "Network"
check "an interface besides lo is up"        sh -c "ip -o link show up | grep -v ' lo:'"
check "default route"                        sh -c "ip route | grep -q '^default'"
soft  "ping 1.1.1.1 (raw Internet)"          ping -c1 -W3 1.1.1.1
soft  "ping linuxfromscratch.org (DNS)"      ping -c1 -W3 www.linuxfromscratch.org
soft  "HTTPS download with wget"             wget -q --spider https://ftp.gnu.org/gnu/

section "Tools needed during the defense"
for t in gcc g++ make tar xz gzip bzip2 wget curl git vim less man patch perl python3; do
    check "$t"                               command -v "$t"
done
check "gcc can compile and run a program"    sh -c 'echo "int main(void){return 0;}" > /tmp/.t.c && gcc /tmp/.t.c -o /tmp/.t && /tmp/.t'
rm -f /tmp/.t /tmp/.t.c

section "Packages from the subject's list (spot check)"
for t in attr getfacl autoconf automake bash bc ld bison bzip2 checkmk diff udevadm \
         mkfs.ext4 file find flex gawk gettext grep groff grub-install gzip ip ping \
         intltoolize loadkeys kmod less libtool m4 man ncursesw6-config \
         patch perl pkg-config ps killall readlink sed passwd syslogd init tar tclsh \
         makeinfo mount vim xz; do
    check "$t"                               command -v "$t"
done

section "Bonus (only WARN: needs 10-bonus.sh)"
for t in Xorg startx dwm st htop sudo; do
    soft "$t"                                command -v "$t"
done
soft  "graphics card for X (/dev/dri/card0)" test -e /dev/dri/card0
soft  "user $LOGIN exists, in group wheel"   sh -c "id -nG $LOGIN | grep -qw wheel"

# --screen: rehearse the scale's "real test" (build GNU screen 4.5.1) in /tmp
# without installing it, so the evaluator still sees a fresh install.
if [ "${1-}" = --screen ]; then
    section "Rehearsal: build screen-4.5.1 (not installed)"
    d=$(mktemp -d)
    # screen 4.5.1 (2017) predates GCC 14, which turned old C habits
    # (implicit declarations, implicit int) into errors. -fpermissive turns
    # them back into warnings.
    check "download screen-4.5.1.tar.gz"     wget -q -P "$d" https://ftp.gnu.org/gnu/screen/screen-4.5.1.tar.gz
    check "configure + make"                 sh -c "cd '$d' && tar -xf screen-4.5.1.tar.gz && cd screen-4.5.1 \
        && ./configure --prefix=/usr/local CFLAGS='-O2 -fpermissive' && make -j\$(nproc)"
    check "the binary runs"                  sh -c "'$d/screen-4.5.1/screen' -v | grep -q 'Screen version'"
    rm -rf "$d"
fi

echo
echo "Result:${G}$pass passed${N}, ${Y}$warn warnings${N}, ${R}$fail failed${N}"
[ $fail -eq 0 ]
