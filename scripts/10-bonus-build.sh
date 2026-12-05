#!/bin/bash
# =============================================================================
#  Step 10 (bonus) — chroot side. Started by 10-bonus.sh, which downloads the
#  sources first. Recipes follow BLFS 12.2, trimmed to the minimum.
#
#  The X server is built WITHOUT 3D (no Mesa, no glamor, no GLX): drawing is
#  done by the CPU through the kernel's "modesetting" (KMS) interface. That
#  removes Mesa and LLVM, the two biggest X dependencies, and is plenty for a
#  window manager and terminals.
# =============================================================================
[ -d /sources/ft_linux ] || { echo "run via: sudo ./scripts/10-bonus.sh"; exit 1; }
LFS=""
STAGE=bonus
source /sources/ft_linux/scripts/lib.sh
need_root
check_login
SRC=/sources/bonus                      # src() looks for tarballs here

# The BLFS conventions for every X package: install under /usr.
export XORG_PREFIX=/usr
export XORG_CONFIG="--prefix=$XORG_PREFIX --sysconfdir=/etc --localstatedir=/var --disable-static"

# Many X packages use the same two recipes (MESON_OPTS = extra meson options):
MESON_OPTS=""
# recipe shared by most X packages: configure, make, install
autotools_f() { ./configure $XORG_CONFIG; make; make install; ldconfig; }
# recipe for packages built with meson + ninja ($MESON_OPTS = extra options)
meson_f()     { mkdir build; cd build
                meson setup --prefix=$XORG_PREFIX --buildtype=release .. $MESON_OPTS
                ninja; ninja install; ldconfig; }

# =============================================================================
#  1. Xorg — the X server
# =============================================================================

# --- fonts and images (text rendering for dwm and st) -----------------------
libpng_f() { ./configure --prefix=/usr --disable-static; make; make install; }

# FreeType: draws the letters of TrueType fonts
freetype_f() {
    # enable the extra "valid" modules and subpixel rendering, as BLFS does
    sed -ri "s:.*(AUX_MODULES.*valid):\1:" modules.cfg
    sed -r "s:.*(#.*SUBPIXEL_RENDERING) .*:\1:" -i include/freetype/config/ftoption.h
    ./configure --prefix=/usr --enable-freetype-config --disable-static
    make; make install
}

# Fontconfig: finds installed fonts and picks the right one
fontconfig_f() {
    ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-docs
    make; make install
}

# DejaVu: ready-made TrueType files, nothing to compile. fc-cache indexes them.
dejavu_f() {
    install -v -d -m755 /usr/share/fonts/dejavu
    install -v -m644 ttf/*.ttf /usr/share/fonts/dejavu
    fc-cache -v /usr/share/fonts/dejavu
}

# --- the X protocol and client libraries -----------------------------------
utilmacros_f() { ./configure $XORG_CONFIG; make install; }
# xorgproto: header files describing the X protocol
xorgproto_f()  { mkdir build; cd build; meson setup --prefix=$XORG_PREFIX ..; ninja; ninja install; }
# xcb-proto: XML description of the X protocol, used to generate libxcb
xcbproto_f()   { PYTHON=python3 ./configure $XORG_CONFIG; make install; }
# libxcb: low-level library that talks the X protocol
libxcb_f()     { ./configure $XORG_CONFIG --without-doxygen; LC_ALL=en_US.UTF-8 make; make install; ldconfig; }

# The rest of the client libraries (BLFS "Xorg Libraries", only the ones used
# here). Order matters: each one needs some of the previous ones.
XLIBS=(xtrans libX11 libXext libICE libSM libXt libXmu libXfixes libXrender
       libXcursor libfontenc libXfont2 libXft libXi libXinerama libXrandr
       libpciaccess libxkbfile)
# build one X client library ($XLIB); a few need special options
xlib_f() {
    case "$XLIB" in
        libXfont2)    ./configure $XORG_CONFIG --disable-devel-docs ;;
        libXt)        ./configure $XORG_CONFIG --with-appdefaultdir=/etc/X11/app-defaults ;;
        libpciaccess) meson_f; return ;;
        *)            ./configure $XORG_CONFIG ;;
    esac
    make; make install; ldconfig
}

# --- the server ---------------------------------------------------------------
xorg_server_f() {
    mkdir build; cd build
    # glamor/glx off  -> no Mesa needed (software drawing on top of KMS)
    # suid_wrapper    -> a normal user can run startx (see Xwrapper.config)
    # systemd_logind  -> we use SysVinit, there is no logind
    meson setup .. --prefix=$XORG_PREFIX --localstatedir=/var \
        -D glamor=false -D glx=false -D dri3=false \
        -D systemd_logind=false -D suid_wrapper=true -D secure-rpc=false \
        -D xvfb=false -D xnest=false -D xephyr=false \
        -D docs=false -D devel-docs=false \
        -D xkb_output_dir=/var/lib/xkb
    ninja; ninja install
    chmod -v u+s /usr/libexec/Xorg.wrap 2>/dev/null || true
    mkdir -pv /etc/X11/xorg.conf.d
    # X keeps its sockets here; recreate them at every boot (LFS cleanfs script)
    install -v -d -m1777 /tmp/.{ICE,X11}-unix
    grep -q X11-unix /etc/sysconfig/createfiles 2>/dev/null || cat >> /etc/sysconfig/createfiles <<"EOF"
/tmp/.ICE-unix dir 1777 root root
/tmp/.X11-unix dir 1777 root root
EOF
    # No logind on SysVinit: the wrapper must keep root rights to open
    # the graphics card and the input devices.
    cat > /etc/X11/Xwrapper.config <<"EOF"
allowed_users=console
needs_root_rights=yes
EOF
}

# --- keyboard and mouse: libinput reads /dev/input/event*, ------------------
#     xf86-input-libinput connects it to X
libevdev_f() { MESON_OPTS="-D documentation=disabled" meson_f; }
# libinput: turns raw keyboard/mouse events into clean input for X
libinput_f() { MESON_OPTS="-D debug-gui=false -D tests=false -D libwacom=false -D udev-dir=/usr/lib/udev" meson_f; }
# mtdev: multi-touch event helper, needed by libinput
mtdev_f()    { ./configure --prefix=/usr --disable-static; make; make install; }

# --- startx: xinit + the session it starts -------------------------------------
xinit_f() {
    ./configure $XORG_CONFIG --with-xinitdir=/etc/X11/app-defaults
    make; make install; ldconfig
}

# The default session for every user (~/.xinitrc overrides it). Our touch:
# the dwm status bar shows the login, kernel release, load and time.
session_f() {
    cat > /etc/X11/app-defaults/xinitrc <<EOF
#!/bin/sh
# Started by "startx". Ends when dwm exits (Alt+Shift+Q).
setxkbmap us
while true; do
    xsetroot -name " $LOGIN | \$(uname -r) | load \$(cut -d' ' -f1 /proc/loadavg) | \$(date '+%a %d %b %H:%M') "
    sleep 20
done &
exec dwm
EOF
    chmod -v 755 /etc/X11/app-defaults/xinitrc
}

build libpng       'libpng-[0-9]*'        libpng_f
build freetype      'freetype-[0-9]*'      freetype_f
build fontconfig    'fontconfig-[0-9]*'    fontconfig_f
build dejavu        'dejavu-fonts-*'       dejavu_f

build util-macros   'util-macros-*'        utilmacros_f
build xorgproto     'xorgproto-*'          xorgproto_f
build libXau        'libXau-[0-9]*'        autotools_f
build libXdmcp      'libXdmcp-[0-9]*'      autotools_f
build xcb-proto     'xcb-proto-*'          xcbproto_f
build libxcb        'libxcb-[0-9]*'        libxcb_f
for XLIB in "${XLIBS[@]}"; do
    build "$XLIB"   "$XLIB-[0-9]*"         xlib_f
done

build xbitmaps      'xbitmaps-*'           autotools_f
build libxcvt       'libxcvt-*'            meson_f
build pixman        'pixman-*'             meson_f
MESON_OPTS="-D udev=true -D valgrind=disabled"
build libdrm        'libdrm-*'             meson_f
MESON_OPTS=""
build font-util     'font-util-*'          autotools_f
build xkbcomp       'xkbcomp-*'            autotools_f
build xkeyboard-config 'xkeyboard-config-*' meson_f
build xorg-server   'xorg-server-*'        xorg_server_f

build mtdev         'mtdev-*'              mtdev_f
build libevdev      'libevdev-*'           libevdev_f
build libinput      'libinput-[0-9]*'      libinput_f
build xf86-input-libinput 'xf86-input-libinput-*' autotools_f

build xauth         'xauth-*'              autotools_f
build xrandr        'xrandr-*'             autotools_f
build setxkbmap     'setxkbmap-*'          autotools_f
build xsetroot      'xsetroot-*'           autotools_f
build xinit         'xinit-*'              xinit_f

# =============================================================================
#  2. dwm and 3. st — configured by editing C headers, built with plain make.
#     Their config.mk expects X in /usr/X11R6; ours is in /usr.
# =============================================================================
SUCKLESS="PREFIX=/usr X11INC=/usr/include X11LIB=/usr/lib FREETYPEINC=/usr/include/freetype2"

# dwm: the window manager (places windows, draws the top bar)
dwm_f() {
    cp config.def.h config.h            # dwm's settings: keys, colors, fonts
    make $SUCKLESS
    make $SUCKLESS install
}

# st: the terminal emulator that dwm opens
st_f() {
    # st's default font (Liberation Mono) is not installed: use DejaVu
    sed 's/Liberation Mono:pixelsize=12/DejaVu Sans Mono:pixelsize=14/' config.def.h > config.h
    make $SUCKLESS
    make $SUCKLESS install              # also compiles st's terminfo with tic
}

build dwm           'dwm-*'                dwm_f
build st            'st-[0-9]*'            st_f
step  session       session_f

# =============================================================================
#  4. htop — needs only ncurses, which LFS already has
# =============================================================================
htop_f() { ./configure --prefix=/usr; make; make install; }
build htop          'htop-*'               htop_f

# =============================================================================
#  5. sudo + a normal user named after the login
# =============================================================================
sudo_f() {
    ./configure --prefix=/usr --libexecdir=/usr/lib --with-secure-path \
        --with-env-editor --with-passprompt="[sudo] password for %p: "
    make; make install
    # members of the "wheel" group may run any command as root
    cat > /etc/sudoers.d/00-sudo <<"EOF"
Defaults secure_path="/usr/sbin:/usr/bin"
%wheel ALL=(ALL) ALL
EOF
    chmod 440 /etc/sudoers.d/00-sudo
}

# create the normal user (your login) in the wheel group, for sudo
user_f() {
    id "$LOGIN" >/dev/null 2>&1 || useradd -m -s /bin/bash -G wheel,video,input,audio "$LOGIN"
    id "$LOGIN"
}

build sudo          'sudo-*'               sudo_f
step  user          user_f

# Password for the new user (interactive, outside the logged steps).
if passwd -S "$LOGIN" | awk '{exit $2 == "P" ? 0 : 1}'; then
    ok "$LOGIN already has a password"
else
    info "Choose a password for the user $LOGIN"
    until passwd "$LOGIN"; do echo "try again"; done
fi

ok "Bonus installed. Boot the distro, log in as $LOGIN and run: startx"
