# ft_linux — a handmade Linux distribution

> Nothing on this disk was installed from a package: every binary, from the C
> library to the kernel, was compiled here from its original source code.

**42 login:** `mougnou` · **Base:** Linux From Scratch 12.2 (SysVinit) · **Kernel:** 6.10 · **Arch:** x86_64

---

## What this project is about

- Turning an empty virtual disk into a system that boots on its own
- Learning why a separate (cross) toolchain is needed, and how it keeps the new
  system independent from the machine that built it
- Configuring and compiling a Linux kernel by hand
- Laying out a root filesystem that follows the FHS
- Wiring the boot path: GRUB → kernel → SysVinit → login

The goal is not to *use* Linux but to see every piece that makes it run.

## The three books behind it

| Book | Role here |
|---|---|
| **LFS** — Linux From Scratch | The method: toolchain, base packages, configuration, kernel, bootloader. This repo follows the 12.2 SysVinit edition: <https://www.linuxfromscratch.org/lfs/view/12.2/> |
| **BLFS** — Beyond LFS | Software beyond the base system. Used for the defense requirements only: CA certificates, wget, curl, git. |
| **ALFS** — Automated LFS | The idea of scripting the book. The `scripts/` folder plays that role, in a lightweight way. |

---

## At a glance

| Requirement (subject) | This system |
|---|---|
| Kernel ≥ 4.0, version contains the login | `uname -r` → `6.10.5-mougnou` |
| Sources in `/usr/src/kernel-$(version)` | `/usr/src/kernel-6.10.5` |
| Kernel file name | `/boot/vmlinuz-6.10.5-mougnou` |
| ≥ 3 partitions | `/boot` (ext2) · swap · `/` (ext4) |
| Module loader | udev (LFS flavour) + kmod |
| Hostname | `mougnou` |
| Init / service manager | SysVinit + LFS boot scripts |
| Bootloader | GRUB 2, BIOS/MBR |
| Internet | eth0, static VirtualBox NAT address, DNS |
| Download and build software | wget, curl, git, gcc, make, HTTPS certificates |
| Bonus | Xorg + dwm + st, htop, sudo (see [Bonus](#bonus)) |

---

## How the build is organised

The build is cut into **numbered stages**, one script each, always run in
increasing order. Every script reads one shared settings file
(`config.sh`) and one helper library (`scripts/lib.sh`).

```
config.sh                    settings: login, target disk, network, versions
scripts/
  lib.sh                     helpers shared by every stage
  0-host-check.sh   host     are the host's tools good enough?  (--install fixes them)
  1-partition.sh    host     MBR table, 3 partitions, filesystems   ⚠ wipes LFS_DISK
  2-prepare.sh      host     fetch + verify sources, base dirs, user "lfs"
  3-toolchain.sh    host     cross-toolchain + temporary tools (runs 3-toolchain-lfs.sh as lfs)
  4-chroot-tools.sh chroot   FHS tree, passwd/group, last temporary tools
  5-system.sh       chroot   the final system, ~80 packages in book order
  6-configure.sh    chroot   boot scripts, network, hostname, inittab, profile
  7-kernel-grub.sh  chroot   fstab, kernel build, GRUB
  8-extras.sh       chroot   CA certificates, wget, curl, git
  9-verify.sh       distro   checks every rule of the subject on the booted system
  10-bonus.sh       host     bonus: downloads bonus/sources.list, then runs
  10-bonus-build.sh chroot     Xorg, dwm, st, htop, sudo + a user named after the login
  run-all.sh        host     chains stages 0 → 8 (or resumes from stage N)
  mount.sh / umount.sh / chroot.sh / checksum.sh   small utilities
docs/
  ft_linux_guide.pdf         full study guide (concepts → build → defense)
  defense.md                 checklist for the evaluation
bonus/
  sources.list               URLs (+ md5) of the bonus packages
```

### How a stage builds a package

Each package is a short shell function containing **only** what is specific to
it. A helper (`build` in `lib.sh`) does the unpacking, the logging and the
cleanup:

```bash
grep_f() {
    sed -i "s/echo/#echo/" src/egrep.sh
    ./configure --prefix=/usr
    make
    make install
}
build grep 'grep-[0-9]*.tar.*' grep_f
```

- output goes to `/mnt/lfs/sources/logs/<stage>-<package>.log`
- when a package finishes, a marker is written to `/mnt/lfs/sources/.stamps/`.
  Re-running a stage skips everything already marked, so **a failure costs
  you one package, not the whole stage**
- on failure, the end of the log is printed and the build stops

### Where each stage runs

The build moves through three environments:

1. **The host, as root**: disk work, downloads, mounting (stages 0–2).
2. **The host, as the unprivileged `lfs` user**, in an empty environment
   (stage 3). This user can't damage the host, and no host setting leaks into
   the build.
3. **Inside the chroot** (stages 4–8). `chroot.sh` mounts `/dev`, `/proc`,
   `/sys`, `/run` into `/mnt/lfs` and switches the root directory there, so
   only programs built for the new system are visible.

### Shared variables

`config.sh` and `lib.sh` give every stage the same picture of the build:

| Variable | Value | Used for |
|---|---|---|
| `LOGIN` | `mougnou` | hostname, kernel suffix, kernel file name |
| `LFS_DISK` | `/dev/sdb` | the disk that becomes the distro |
| `LFS` | `/mnt/lfs` on the host, empty in the chroot | root of the system under construction |
| `LFS_TGT` | `x86_64-lfs-linux-gnu` | name of the cross target (stage 3) |
| `SRC` | `$LFS/sources` | tarballs, patches, logs, stamps |
| `MAKEFLAGS` | `-j$(nproc)` | compile on every CPU core |
| `STAGE` | `ch5`, `ch8`, … | prefix of log and stamp files |
| `RUN_TESTS` | `0` | `1` runs every `make check` (much slower) |

---

## Background in five minutes

### Why build a compiler twice?

The host's `gcc` links against the host's C library. If we used it directly,
the new system would depend on files that disappear once it boots alone. So:

```
host gcc ──builds──▶ cross gcc (x86_64-lfs-linux-gnu, in /mnt/lfs/tools)
cross gcc ──builds──▶ glibc + temporary tools inside /mnt/lfs
  └── chroot ──▶ final gcc, glibc and every package, built by the new system itself
```

| Word | Meaning in this build |
|---|---|
| build | the machine compiling: the Debian host |
| host | the machine the result runs on: the new system |
| target | what a compiler produces code for: `x86_64-lfs-linux-gnu` |

### Boot path

```
BIOS ─▶ GRUB (MBR of the disk) ─▶ /boot/grub/grub.cfg
     ─▶ /boot/vmlinuz-6.10.5-mougnou  root=PARTUUID=…
     ─▶ /sbin/init (SysVinit) ─▶ /etc/inittab
     ─▶ rc S: virtual fs, udev, swap, fsck, mount   ─▶ rc 3: syslog, network
     ─▶ agetty ─▶ login ─▶ bash
```

### Disk layout

| Partition | FS | Size | Why |
|---|---|---|---|
| `sdb1` → `/boot` | ext2 | 512 MB | GRUB only needs to read a tiny, journal-free filesystem |
| `sdb2` → swap | swap | 2 GB | overflow memory |
| `sdb3` → `/` | ext4 | rest | journaled, robust root filesystem |

GRUB and `/etc/fstab` refer to partitions by **UUID / PARTUUID**, not by
`/dev/sdX`, so the system still boots after the disk changes position.

### Kernel choices

- start from `make defconfig`, then set the options by script
  (`scripts/config`), so the configuration can be rebuilt the same way
- `CONFIG_LOCALVERSION="-mougnou"` puts the login in the version
- disk controller (AHCI) and ext4 are **built in**: the kernel needs them
  before any module can be read from `/`
- the network driver `e1000` is a **module**: udev loads it on its own at boot,
  which shows the module loader working

### Inspecting a running system

```sh
uname -r ; cat /proc/version          # kernel
lsblk -f ; blkid ; swapon --show      # disks, UUIDs, swap
hostname ; cat /etc/hostname          # identity
lsmod ; ps aux | grep udevd           # modules and their loader
ip a ; ip r ; cat /etc/resolv.conf    # network
```

---

## The building blocks, one by one

### Glibc — the floor everything stands on
The GNU C library wraps the kernel's system calls (`open`, `read`, `fork`…)
into C functions, provides `malloc`, `printf`, locales and time zones, and
ships the **dynamic loader** (`/lib64/ld-linux-x86-64.so.2`) that loads shared
libraries when a program starts. Nearly every binary depends on it, so a
mistake here breaks the whole system. That's why it is built twice (stage 3 for
the new system, stage 5 for good) and why the scripts check the loader path
right after each toolchain build.

### The temporary toolchain (stage 3 — LFS ch. 5–6)
A compiler, assembler/linker and C library built in `/mnt/lfs/tools` with a
made-up target name, so it can't pick up the host's headers or libraries. It
exists only to produce the first programs of the new system: bash, coreutils,
make, sed, tar, a second GCC… It is deleted at the end of stage 4.

### The final system (stage 5 — LFS ch. 8)
Inside the chroot every package is built again, this time by tools that
belong to the new system. After that nothing points back to the host: the
system can rebuild itself, which is what "self-hosted" means.

### Bash, coreutils and the userland
`ls`, `cp`, `cat`, `chmod`, `grep`, `sed`, `awk`, `tar`, the shell itself…
On an everyday distro you never think about them. Here each one is a
separate package with its own place in the build order, which shows how much
of "Linux" is really this layer of small GNU tools.

### The kernel
It schedules processes, manages memory, drives the hardware and implements
the filesystems and the network stack. Building it yourself means choosing
every driver: built in (`=y`, available before `/` is mounted) or module
(`=m`, a `.ko` file loaded on demand). The configuration is applied by script,
so it can be reproduced exactly.

### udev + kmod — the module loader
When the kernel finds a device it sends a *uevent*. `udevd` catches it,
creates the node in `/dev`, sets its permissions and, through kmod, runs
`modprobe` on the device's modalias. At boot `udevadm trigger` replays the
events for hardware that was already there. That's how `e1000` gets loaded
without anyone typing a command.

### SysVinit — process number 1
The first program the kernel starts. It reads `/etc/inittab`, runs the
`S` scripts of `/etc/rc.d/rcS.d` (mount virtual filesystems, start udev,
enable swap, check and mount disks, set the hostname), then the scripts of
runlevel 3 (logger, network), and finally keeps a login prompt alive on
tty1–tty6. Every step is a plain shell script you can open and read.

### GRUB — from firmware to kernel
The BIOS only knows how to run the first 512 bytes of a disk. GRUB puts a tiny
loader there, which pulls in the rest of GRUB, reads `/boot/grub/grub.cfg`,
loads the kernel into memory and hands it its command line (`root=`, `ro`,
`rootwait`, `net.ifnames=0`).

### The filesystem hierarchy
Directories are created by hand following the FHS: configuration in `/etc`,
programs and libraries under `/usr` (`/bin`, `/sbin`, `/lib` are symlinks to
it), variable data in `/var`, runtime data in `/run`, kernel interfaces in
`/proc` and `/sys`, and software added later in `/usr/local`.

---

## Building it

### Host requirements

- an x86_64 machine (the school computers) with VirtualBox
- a host VM running **Debian 12** (or Ubuntu 24.04) with sudo rights
- the build tools listed by `0-host-check.sh`; `--install` sets them up

**Why Debian 12?** LFS 12.2 expects fairly recent host tools (GCC ≥ 5.2,
Binutils ≥ 2.13, Python ≥ 3.4, Linux ≥ 4.19…). Debian 12 meets every
minimum, is stable, and has a small netinst image. An older host such as
Debian 10 is only needed for older LFS books with 4.x kernels.

### 1. VirtualBox

- a host VM with **Debian 12** (or Ubuntu 24.04), 4+ CPUs, 4–8 GB RAM
- disk 1: `host.vdi` 25 GB for Debian · disk 2: `lfs.vdi` 40 GB, left empty
- **EFI disabled** (this build uses BIOS + MBR), network in **NAT** mode
- keep the VM on persistent storage (an internal SSD, not a USB hard drive)
- **no snapshots**: a snapshot sends every later write into a separate
  differencing file, so `lfs.vdi` itself would no longer hold your system and
  its checksum would be meaningless. The scripts resume on their own anyway.

#### Building on Windows 11

The build runs inside the Debian VM, so Windows only hosts VirtualBox:

- the PC must have an **x64** CPU (Settings → System → About → *System type*);
  ARM laptops have the same problem as an Apple Silicon Mac
- turn on **AMD-V / SVM** (or Intel VT-x) in the BIOS. Task Manager →
  Performance → CPU should say *Virtualization: Enabled*
- turn **Hyper-V off**, or VirtualBox runs slowly (green turtle icon). Run
  `bcdedit /set hypervisorlaunchtype off` in an admin terminal and reboot
  (`... auto` turns it back on); also turn off *Memory integrity* in Windows
  Security → Device security → Core isolation
- plug in the charger, pick the *Performance* power mode, set sleep to
  *Never*, and pause Windows Update for the night of the build
- give the host VM about half the CPU threads and 12–16 GB RAM on a 32 GB machine
- **clone the repo inside the Debian VM**, not on Windows. `.gitattributes`
  forces Unix line endings anyway, but files edited with Windows tools can
  still pick up CRLF, which bash rejects (`$'\r': command not found`).
  Fix: `sed -i 's/\r$//' config.sh scripts/*.sh`
- to boot the result, create a second VM (*Linux 2.6 / 3.x / 4.x 64-bit*,
  EFI off, NAT, graphics VMSVGA) whose only disk is `lfs.vdi` on SATA port 0.
  That is the VM you will use at the defense

### 2. Inside the host VM

```sh
sudo apt update && sudo apt install -y git
git clone <repo> ft_linux && cd ft_linux
lsblk                                      # the empty disk must match LFS_DISK in config.sh
sudo ./scripts/0-host-check.sh --install
```

Then either everything in one go (inside `tmux`, it runs for hours):

```sh
sudo ./scripts/run-all.sh          # resume later with: sudo ./scripts/run-all.sh <N>
```

or stage by stage:

```sh
sudo ./scripts/1-partition.sh
sudo ./scripts/2-prepare.sh
sudo ./scripts/3-toolchain.sh
sudo ./scripts/chroot.sh 4-chroot-tools.sh
sudo ./scripts/chroot.sh 5-system.sh
sudo ./scripts/chroot.sh 6-configure.sh      # asks for the root password
sudo ./scripts/chroot.sh 7-kernel-grub.sh
sudo ./scripts/chroot.sh 8-extras.sh
sudo ./scripts/umount.sh
```

After a host reboot: `sudo ./scripts/mount.sh`. To look around inside the new
system: `sudo ./scripts/chroot.sh`.

### 3. First boot

Power off, move `lfs.vdi` to **SATA port 0** (or detach `host.vdi`), start the
VM, pick the GRUB entry, log in as `root`, then:

```sh
/sources/ft_linux/scripts/9-verify.sh --screen    # also rehearses the screen install
```

### Build time

Roughly **6–12 hours** of compiling on 4 cores, nearly all of it in stages 3
and 5. Details per stage are in `docs/ft_linux_guide.pdf` (chapter 17).

---

## Bonus

The subject's bonus: *install whatever you want, special points for an X
server and a window manager*. Five small items, each easy to explain:

| # | Item | What it is | Why this one |
|---|---|---|---|
| 1 | **Xorg** | the X server: owns the screen, keyboard and mouse, and lets programs draw windows | the "special points" part |
| 2 | **dwm** | a tiling window manager: places windows side by side, draws the top bar | ~2000 lines of C, configured by editing `config.h` |
| 3 | **st** | a terminal emulator for X | same authors as dwm, tiny, opens with Alt+Shift+Enter |
| 4 | **htop** | an interactive `top`: CPU, memory, processes | needs only ncurses, already in LFS |
| 5 | **sudo** | lets a normal user run one command as root | comes with a user `mougnou` in the `wheel` group |

### How the graphics work (the part to explain)

```
dwm / st  ──Xlib──▶  Xorg  ──KMS (/dev/dri/card0)──▶  kernel vmwgfx driver  ──▶  VirtualBox screen
                      ▲
          libinput ◀── /dev/input/event*  ◀── kernel evdev  ◀── keyboard, mouse
```

- The kernel does the hardware part: `vmwgfx` (the VirtualBox VMSVGA graphics
  card) exposes the screen as `/dev/dri/card0`, `evdev` exposes the keyboard
  and mouse as `/dev/input/event*`. Both are enabled in `7-kernel-grub.sh`;
  udev loads `vmwgfx` automatically, another module-loader demo.
- Xorg's built-in **modesetting** driver draws into that screen with the CPU.
  There is no 3D: no Mesa, no glamor, no GLX. That removes the two biggest X
  dependencies (Mesa and LLVM) and is enough for a window manager.
- `startx` (xinit) starts Xorg, then runs `/etc/X11/app-defaults/xinitrc`:
  it sets the keyboard layout, starts a loop that writes the login, kernel,
  load and time into dwm's bar (with `xsetroot`), then runs `dwm`.

### Build and use

After stage 8, before the checksum (the bonus changes the disk):

```sh
sudo ./scripts/10-bonus.sh        # ~45 packages, roughly 1 hour; asks a password for mougnou
```

VirtualBox: *Display → Graphics Controller: VMSVGA*, 3D acceleration off.
On the booted distro, log in as `mougnou`, then:

```sh
startx                            # starts X with dwm
htop                              # in the terminal
sudo whoami                       # -> root
```

dwm keys: **Alt+Shift+Enter** opens st, **Alt+J/K** moves between windows,
**Alt+Shift+C** closes one, **Alt+Shift+Q** leaves X. If X fails, read
`/var/log/Xorg.0.log`, or `~/.local/share/xorg/Xorg.0.log` when started as a user.

---

## Submission

The repository holds the scripts and `disk.sha1`, never the disk itself:

```sh
./scripts/checksum.sh /path/to/lfs.vdi       # = shasum < lfs.vdi
```

On Windows, with the VM powered off, in PowerShell (the same SHA-1, in lowercase):

```powershell
(Get-FileHash .\lfs.vdi -Algorithm SHA1).Hash.ToLower() | Out-File -Encoding ascii disk.sha1
```

Copy `lfs.vdi` only with a plain file copy. VirtualBox's *Clone* or *Copy*
writes a new disk ID into the file, which changes its checksum.

Booting the VM changes the disk, so take the checksum last and keep an
untouched copy of `lfs.vdi` for the evaluation. See `docs/defense.md`.

### Defense day

Nothing is compiled during the evaluation. The long build happens *before*
you submit. On the day:

1. the evaluator checks that `shasum < lfs.vdi` matches `disk.sha1` (a few minutes)
2. the VM boots (under a minute)
3. you show the requirements: `uname -r`, `/boot`, partitions, hostname,
   udev, network… (`9-verify.sh` covers them all)
4. the evaluator runs the scale's two test scripts (`ft_linux_basic.sh` must
   score perfectly, `ft_linux_others.sh` is rated 0–5)
5. **the real test**: you download and install `screen-4.5.1` live. It's from 2017,
   so with our GCC 14 configure it with `CFLAGS="-O2 -fpermissive"`
   (see `docs/defense.md`). Rehearse it beforehand with `9-verify.sh --screen`
6. the bonus demo: `startx`, dwm, st, htop, sudo
