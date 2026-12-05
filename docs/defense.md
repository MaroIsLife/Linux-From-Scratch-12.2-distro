# Defense checklist

First run `/sources/ft_linux/scripts/9-verify.sh --screen` on the booted distro: it
checks all of the rules below and rehearses the screen build. Then rehearse showing each
one by hand and explaining it. Do all of this **before** taking the checksum.

## How the correction scale runs (in order)

1. **Checksum** of your disk vs `disk.sha1` in the repo. Mismatch = the evaluation stops.
2. **Basics**: Linux kernel, version + sources, ≥ 3 partitions, module loader,
   bootloader + `vmlinuz-<version>-<login>`, daemon manager.
3. **`ft_linux_basic.sh`** (attached to the scale): must be a perfect score, or it stops.
4. **`ft_linux_others.sh`**: rated 0–5.
5. **Editor** (vim gets extra points) and **Internet** (network module + ping/curl).
6. **The real test: install `screen-4.5.1`**. If it fails, the grade is 0.
7. **Bonus demo**, rated 0–5, extra for X server + window manager.

Download `ft_linux_basic.sh` and `ft_linux_others.sh` from the scale page as soon as you
can see it, and run both on your distro before the defense.

### About "Linux 4.x" and `/usr/src/linux-4.x`

The scale is older than the subject. The subject (what you are graded on) says
*kernel ≥ 4.0* and *sources in `/usr/src/kernel-$(version)`*. This system has
6.10.5, with the sources in `/usr/src/kernel-6.10.5` **and** a link
`/usr/src/linux-6.10.5`, so both paths work. If asked: a 4.x kernel no longer
compiles cleanly with a 2024 GCC, and the subject explicitly allows ≥ 4.0.

## Mandatory requirements

| Requirement | Show it with | Expected |
|---|---|---|
| Kernel ≥ 4.0 with your login | `uname -r` | `6.10.5-mougnou` |
| Kernel sources location | `ls -ld /usr/src/kernel-* /usr/src/linux-*` | `kernel-6.10.5` + link `linux-6.10.5` |
| Version in the logs | `dmesg \| grep 'Linux version'` | `Linux version 6.10.5-mougnou ...` |
| Kernel image name | `ls /boot` | `vmlinuz-6.10.5-mougnou` |
| Bootloader | `cat /boot/grub/grub.cfg` | entry loads `/vmlinuz-6.10.5-mougnou` |
| 3 partitions | `lsblk -f` · `cat /etc/fstab` · `swapon --show` | `/boot`, `/`, swap |
| Hostname | `hostname` · `cat /etc/hostname` | `mougnou` |
| Init system | `ps -p 1 -o comm=` · `cat /etc/inittab` · `ls /etc/rc.d/` | `init` (SysVinit) |
| Module loader | `ps aux \| grep udevd` · `lsmod` | udevd running, `e1000` loaded |
| Network module | `lsmod \| grep e1000` · `ip addr` | driver loaded, `eth0` has an address |
| FHS | `ls /` | standard layout |
| Internet | `ping -c3 1.1.1.1` · `ping -c3 google.com` | replies (IP, then DNS) |
| Download sources | `wget https://ftp.gnu.org/gnu/hello/hello-2.12.1.tar.gz` | downloads over HTTPS |
| Install a package | see below | `hello` runs |
| Packages from the list | `bash --version`, `gcc --version`, `vim --version`, `man ls`... | present |

### The real test: install screen 4.5.1 (grade 0 if it fails)

```bash
cd /tmp
wget https://ftp.gnu.org/gnu/screen/screen-4.5.1.tar.gz
tar -xf screen-4.5.1.tar.gz && cd screen-4.5.1
./configure --prefix=/usr/local CFLAGS="-O2 -fpermissive"
make
make install
screen          # Ctrl-A then D to detach, `screen -r` to come back, `exit` to quit
```

**Why `-fpermissive`?** screen 4.5.1 is from 2017. GCC 14 turned old C habits
(calling a function without declaring it, `int` left implicit) into errors, so
both its `configure` tests and its code can fail. `-fpermissive` turns them back
into warnings. Explaining this to the evaluator shows you understand your toolchain.

### Module loader demo

```bash
lsmod                      # e1000 (network driver) was loaded by udev at boot
modprobe -r iso9660        # unload (if loaded)
modprobe iso9660 && lsmod | grep iso9660
modinfo e1000 | head
```

## Bonus (only graded if everything above is perfect)

| Item | Show it with | Expected |
|---|---|---|
| Xorg | log in as `mougnou`, `startx` | dwm bar with login, kernel, time |
| dwm | Alt+Shift+Enter, Alt+J/K, Alt+Shift+C | tiles windows, focus, close |
| st | the terminal that opens | a working shell |
| htop | `htop` in st | live CPU/memory/process view |
| sudo | `sudo whoami` as `mougnou` | `root` |
| graphics driver | `lsmod \| grep vmwgfx` · `ls /dev/dri` | loaded by udev, `card0` |

- **What is an X server?** The program that owns the screen, keyboard and
  mouse. Applications (clients) ask it to draw windows over a socket
  (`/tmp/.X11-unix/X0`).
- **What is a window manager?** A special X client that decides where windows
  go and draws their decorations. dwm tiles them automatically.
- **Why no 3D?** Xorg uses its built-in `modesetting` driver with CPU drawing
  on top of the kernel's KMS (`vmwgfx`). Skipping Mesa/LLVM saves hours of
  compiling and is enough for a desktop.
- **How does a normal user start X without logind?** `Xorg.wrap` is setuid root
  and `/etc/X11/Xwrapper.config` says `needs_root_rights=yes`.

## Questions you should be able to answer

- **What is a distro?** The Linux kernel + a userspace (libc, shell, tools)
  + configuration, assembled so it all works together.
- **Boot sequence?** BIOS → GRUB (MBR of the disk) → reads `grub.cfg` →
  loads `vmlinuz` → kernel mounts `/` (PARTUUID) → runs `/sbin/init` →
  `inittab` → `rc S` (mount, udev, swap...) → `rc 3` (syslog, network) →
  `agetty` → `login`.
- **Why a cross-toolchain (ch5)?** So the new system is built against its own
  glibc and doesn't depend on any host library.
- **What does chroot do?** Changes the apparent `/` for a process: we use the
  host's kernel but only see/build the new system's files.
- **What is udev?** It receives kernel *uevents* when hardware appears,
  creates `/dev` nodes and runs `modprobe <modalias>` to load the right
  driver.
- **Built-in vs module?** `=y` is compiled into `vmlinuz` (needed to mount
  `/`, e.g. AHCI + ext4); `=m` is a `.ko` in `/lib/modules/<ver>/` loaded on
  demand (e.g. e1000).
- **Why is `/boot` separate?** GRUB only has to read a small, simple ext2
  partition, and the kernel can be swapped without touching `/`.
- **What is swap?** Disk space the kernel uses when RAM is full (`free -h`).
- **How was the version string set?** `CONFIG_LOCALVERSION="-mougnou"` in the
  kernel `.config`.
