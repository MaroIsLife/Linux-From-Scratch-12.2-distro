#!/bin/bash
# =============================================================================
#  Step 6 — system configuration (LFS ch. 9): boot scripts (SysVinit),
#           network, hostname, inittab, clock, shell startup files.
#  Run:  sudo ./scripts/chroot.sh 6-configure.sh
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/chroot.sh $(basename "$0")"; exit 1; }
LFS=""
STAGE=ch9
source /sources/ft_linux/scripts/lib.sh
need_root
check_login

# 9.2 — LFS boot scripts: /etc/rc.d/init.d/* (mountfs, udev, network, ...)
bootscripts_f() {
    make install
}

# 9.4-9.5 — network.
# Kernel option net.ifnames=0 (see grub.cfg) keeps the classic name "eth0".
network_f() {
    install -dv /etc/sysconfig
    cat > "/etc/sysconfig/ifconfig.$NET_IFACE" <<EOF
ONBOOT=yes
IFACE=$NET_IFACE
SERVICE=ipv4-static
IP=$NET_IP
GATEWAY=$NET_GATEWAY
PREFIX=$NET_PREFIX
BROADCAST=$NET_BROADCAST
EOF

    cat > /etc/resolv.conf <<EOF
# DNS servers
nameserver $NET_DNS
nameserver $NET_DNS2
EOF

    echo "$LOGIN" > /etc/hostname           # subject: hostname = your login

    cat > /etc/hosts <<EOF
127.0.0.1  localhost.localdomain localhost
127.0.1.1  ${LOGIN}.localdomain ${LOGIN}
::1        localhost ip6-localhost ip6-loopback
ff02::1    ip6-allnodes
ff02::2    ip6-allrouters
EOF
}

# 9.6 — SysVinit configuration: what init (PID 1) does at boot
inittab_f() {
    cat > /etc/inittab <<"EOF"
# Begin /etc/inittab
# Default runlevel 3 = multi-user with network, text console.
id:3:initdefault:

si::sysinit:/etc/rc.d/init.d/rc S

l0:0:wait:/etc/rc.d/init.d/rc 0
l1:S1:wait:/etc/rc.d/init.d/rc 1
l2:2:wait:/etc/rc.d/init.d/rc 2
l3:3:wait:/etc/rc.d/init.d/rc 3
l4:4:wait:/etc/rc.d/init.d/rc 4
l5:5:wait:/etc/rc.d/init.d/rc 5
l6:6:wait:/etc/rc.d/init.d/rc 6

ca:12345:ctrlaltdel:/sbin/shutdown -t1 -a -r now

su:S06:once:/sbin/sulogin
s1:1:respawn:/sbin/sulogin

1:2345:respawn:/sbin/agetty --noclear tty1 9600
2:2345:respawn:/sbin/agetty tty2 9600
3:2345:respawn:/sbin/agetty tty3 9600
4:2345:respawn:/sbin/agetty tty4 9600
5:2345:respawn:/sbin/agetty tty5 9600
6:2345:respawn:/sbin/agetty tty6 9600
# End /etc/inittab
EOF

    cat > /etc/sysconfig/clock <<"EOF"
# The hardware clock is in UTC
UTC=1
CLOCKPARAMS=
EOF

    cat > /etc/sysconfig/console <<"EOF"
UNICODE="1"
EOF

    # Modules to load at boot, one per line (udev already loads the ones
    # needed by detected hardware; this is for extra ones).
    cat > /etc/sysconfig/modules <<"EOF"
# Begin /etc/sysconfig/modules
# <module> [args]
# End /etc/sysconfig/modules
EOF
}

# 9.7-9.10 — shell startup files, locale, login shells
shell_f() {
    cat > /etc/profile <<"EOF"
# Begin /etc/profile
export LANG=en_US.UTF-8
export PATH=/usr/local/bin:/usr/bin:/usr/local/sbin:/usr/sbin
export EDITOR=vim
export PAGER=less
export HISTSIZE=2000

if [ "$(id -u)" -eq 0 ]; then
    PS1='\[\e[1;31m\]\u@\h\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]# '
else
    PS1='\[\e[1;32m\]\u@\h\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ '
fi
export PS1

alias ls='ls --color=auto'
alias ll='ls -lah'
alias grep='grep --color=auto'
# End /etc/profile
EOF

    cat > /root/.bashrc <<"EOF"
[ -f /etc/profile ] && . /etc/profile
EOF
    cat > /root/.bash_profile <<"EOF"
[ -f ~/.bashrc ] && . ~/.bashrc
EOF

    cat > /etc/inputrc <<"EOF"
# Begin /etc/inputrc
set horizontal-scroll-mode Off
set meta-flag On
set input-meta On
set convert-meta Off
set output-meta On
set bell-style none

"\eOd": backward-word
"\eOc": forward-word
"\e[1~": beginning-of-line
"\e[4~": end-of-line
"\e[5~": beginning-of-history
"\e[6~": end-of-history
"\e[3~": delete-char
"\e[2~": quoted-insert
"\eOH": beginning-of-line
"\eOF": end-of-line
"\e[H": beginning-of-line
"\e[F": end-of-line
# End /etc/inputrc
EOF

    cat > /etc/shells <<"EOF"
/bin/sh
/bin/bash
EOF
}

# 11.1 — identity of the distro
release_f() {
    local kver
    kver=$(ver 'linux-[0-9]*.tar.*')
    cat > /etc/os-release <<EOF
NAME="$DISTRO_NAME"
VERSION="1.0"
ID=$(echo "$DISTRO_NAME" | tr 'A-Z' 'a-z')
PRETTY_NAME="$DISTRO_NAME 1.0 (built from LFS $LFS_VERSION)"
VERSION_CODENAME="how_to_train_your_kernel"
HOME_URL="https://www.linuxfromscratch.org/"
EOF
    cat > /etc/lsb-release <<EOF
DISTRIB_ID="$DISTRO_NAME"
DISTRIB_RELEASE="1.0"
DISTRIB_CODENAME="how_to_train_your_kernel"
DISTRIB_DESCRIPTION="$DISTRO_NAME - Linux $kver-$LOGIN"
EOF
    cat > /etc/issue <<EOF

  Welcome to $DISTRO_NAME  -  kernel \\r on \\m
  Host: \\n   tty: \\l

EOF
    echo "1.0" > /etc/lfs-release
}

build bootscripts 'lfs-bootscripts-[0-9]*.tar.*' bootscripts_f
step  network     network_f
step  inittab     inittab_f
step  shell       shell_f
step  release     release_f

# Root password (interactive, not logged)
if [ ! -f "$STAMP_DIR/ch9-root-password" ] && [ -t 0 ]; then
    info "Set the root password of your new system"
    until passwd root; do echo "try again"; done
    touch "$STAMP_DIR/ch9-root-password"
fi

ok "System configured. Next: sudo ./scripts/chroot.sh 7-kernel-grub.sh"
