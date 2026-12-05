# ft_linux — a handmade Linux distribution

> Nothing on this disk was installed from a package: every binary, from the C
> library to the kernel, was compiled here from its original source code.

**42 login:** `mougnou` · **Base:** Linux From Scratch 12.2 (SysVinit) · **Kernel:** 6.10 · **Arch:** x86_64

**Want to build it?** Jump to [Building it](#building-it): seven steps, from an empty PC to a submitted disk.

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

A complete walkthrough, from an empty Windows 11 PC to a disk ready to submit.
Steps 1–3 are done once. Step 4 is the long build. Expect about one evening of
setup plus a night of compiling.

### What you need

- an **x86_64** PC (Intel or AMD) with VirtualBox 7. On Windows: Settings →
  System → About → *System type* must say **x64-based**. An ARM machine (Apple
  Silicon Mac, Snapdragon laptop) can't build an x86 disk at a usable speed
- about **80 GB free** on an internal SSD, not on a USB hard drive
- **8+ GB of RAM** (16 GB or more makes the build faster)
- an Internet connection (about 1 GB of source code is downloaded)

**Why a Debian 12 host?** LFS 12.2 expects fairly recent host tools (GCC ≥ 5.2,
Binutils ≥ 2.13, Python ≥ 3.4, Linux ≥ 4.19…). Debian 12 meets every
minimum, is stable, and has a small netinst image. An older host such as
Debian 10 is only needed for older LFS books with 4.x kernels.

### Step 1 — Prepare Windows (skip on Linux)

These changes only affect virtualization. Games, files and drivers are not
touched, and each change can be undone (see the rollback plan below).

| Setting | What it is | Why it matters here |
|---|---|---|
| **AMD-V / SVM** (Intel: VT-x) | CPU feature that runs a VM's code directly on the processor | without it VirtualBox is extremely slow or refuses to start |
| **Hyper-V** (Windows hypervisor) | Microsoft's virtualization layer, used by WSL2, Docker Desktop, Windows Sandbox and Memory integrity | while it runs, VirtualBox has to go through it: 1.5–3× slower builds |
| **Memory integrity** (Core isolation / HVCI) | protects the Windows kernel from malicious drivers, using Hyper-V | keeps Hyper-V running even when you turn Hyper-V itself off |

#### 1a. Write down your current state first

Fill in this table before changing anything. The rollback plan restores
exactly these values.

| Check | Where to look | Your value |
|---|---|---|
| SVM | Task Manager → Performance → CPU → *Virtualization* | Enabled / Disabled |
| Hypervisor | admin terminal: `bcdedit /enum {current}`, line `hypervisorlaunchtype` (no line = *Auto*) | Auto / Off |
| Memory integrity | Windows Security → Device security → Core isolation details | On / Off |
| BitLocker | Settings → Privacy & security → Device encryption (or *BitLocker* in the Start menu) | On / Off |

Then two safety nets:

- **If BitLocker / Device encryption is on**, save your recovery key from
  account.microsoft.com/devices/recoverykey *before* opening the BIOS.
  Changing a BIOS setting can make Windows ask for it at the next boot.
- Make a **restore point**: Start menu → *Create a restore point* → *Create*.

#### 1b. Make the changes

1. **SVM**: if Task Manager already says *Virtualization: Enabled*, skip this,
   no BIOS visit needed. Otherwise reboot into the BIOS (F2 on Lenovo Legion,
   or Novo button) → *Configuration* → **AMD SVM Technology: Enabled** → save
   and exit.
2. **Hyper-V off**, in a terminal opened *as administrator*:
   ```powershell
   bcdedit /set hypervisorlaunchtype off
   ```
3. **Memory integrity off**: Windows Security → Device security → Core
   isolation details → *Memory integrity* → Off.
4. **Reboot.** Check: when the build VM runs, VirtualBox shows no green turtle
   icon in its status bar.
5. For the night of the build: plug in the charger, pick the **Performance**
   power mode, set sleep to **Never**, and pause Windows Update.
6. Install **VirtualBox 7** and download the **Debian 12 netinst ISO**
   (`debian-12.x.x-amd64-netinst.iso` from debian.org).

Not touching anything is also an option: VirtualBox 7 runs with Hyper-V on
(green turtle icon), only slower, with the occasional VM crash. The scripts
resume after a crash.

#### 1c. Rollback plan

When the project is done (after the defense if you defend on this PC), or
earlier if a game or app complains, put back the values from 1a:

| Setting | To restore it |
|---|---|
| Hyper-V | admin terminal: `bcdedit /set hypervisorlaunchtype auto`, then reboot |
| Memory integrity | Windows Security → Device security → Core isolation details → On, then reboot |
| SVM | only if it was *Disabled* in 1a: BIOS → *AMD SVM Technology: Disabled*. Leaving it on is harmless |
| VirtualBox | optional: Settings → Apps → *Oracle VirtualBox* → Uninstall. Save `lfs.vdi` first if you still need it |
| Power, sleep, Windows Update | set them back in Settings, or resume updates |

Check that it worked: `msinfo32` → *Virtualization-based security* says
**Running** again when Memory integrity was on before.

If something goes wrong:

- **A game's anti-cheat or an app (WSL2, Docker, Sandbox) stops working**:
  restore Hyper-V and Memory integrity as above. Turn them off again only on
  build days.
- **Windows asks for a BitLocker recovery key after the BIOS change**: enter
  the key saved in 1a. Windows starts normally after that.
- **Memory integrity refuses to turn back on** ("incompatible drivers"): the
  page lists the driver. Update or remove it, then try again. If it is a
  VirtualBox driver, uninstall VirtualBox and retry.
- **Anything else**: Start menu → *Recovery* → *Open System Restore* → choose
  the restore point from 1a.

### Step 2 — Create the build VM

In VirtualBox → *New*:

| Setting | Value |
|---|---|
| Name / type | `ft_linux-host`, Linux, Debian (64-bit) |
| CPUs | about half your CPU threads (8 on a 16-thread Ryzen 9) |
| RAM | 12–16 GB on a 32 GB machine, at least 4 GB |
| Disk 1 | `host.vdi`, 25 GB: Debian goes here |
| **Disk 2** | **`lfs.vdi`, 40 GB, left empty**: this one becomes your distro. Add it in Settings → Storage → SATA controller → *Add hard disk* |
| System | **EFI off** (the distro boots with BIOS + MBR) |
| Network | **NAT** |

Never take **snapshots** of this VM. A snapshot sends every later write into a
separate differencing file, so `lfs.vdi` itself would no longer hold your
system and its checksum would be wrong. The scripts can resume by themselves.

Install Debian from the ISO: no desktop environment, just *SSH server* and
*standard system utilities*. Create your user, then give it sudo rights:

```sh
su -c "apt install -y sudo && usermod -aG sudo $USER"    # then log out and back in
```

### Step 3 — Get the scripts and check the host

Inside the Debian VM:

```sh
sudo apt update && sudo apt install -y git
git clone https://github.com/MaroIsLife/Linux-From-Scratch-12.2-distro.git ft_linux
cd ft_linux
```

Open [`config.sh`](config.sh) and check two values:

- `LOGIN`: your 42 login. It becomes the hostname, the kernel version suffix
  and the kernel file name
- `LFS_DISK`: the empty 40 GB disk. Run `lsblk`: it is the disk with **no
  partitions** and a size of 40G, usually `/dev/sdb`. **This disk is erased.**

Then install the build tools and check the host:

```sh
sudo ./scripts/0-host-check.sh --install
```

It must end with *Host is ready.* If it lists problems, fix them and run it again.

Clone the repo inside Debian, not on Windows. Files touched by Windows editors
can get Windows (CRLF) line endings, which bash rejects with
`$'\r': command not found`. Fix: `sed -i 's/\r$//' config.sh scripts/*.sh`.

### Step 4 — Build (hours, mostly unattended)

Start `tmux`, so the build survives a closed terminal or a dropped SSH session
(`tmux attach` brings it back):

```sh
tmux
sudo ./scripts/run-all.sh
```

`run-all.sh` runs stages 0 → 8 in order. It stops twice to ask you something:

1. **stage 1**: type the disk name exactly as in `config.sh` (for example `/dev/sdb`) to confirm it may be erased
2. **stage 6**: choose the **root password** of your distro

Each finished package is recorded, so after an error, a reboot or a power cut
nothing is lost:

```sh
sudo ./scripts/run-all.sh        # continues where it stopped
sudo ./scripts/run-all.sh 5      # or restart from a given stage
```

If a package fails, the script prints the end of its log; the full log is in
`/mnt/lfs/sources/logs/`. After a host reboot, `sudo ./scripts/mount.sh`
mounts the disk again, and `sudo ./scripts/chroot.sh` opens a shell inside the
new system to look around.

<details>
<summary>The same build, one stage at a time</summary>

```sh
sudo ./scripts/1-partition.sh                # ⚠ erases LFS_DISK
sudo ./scripts/2-prepare.sh                  # downloads + checks every source
sudo ./scripts/3-toolchain.sh                # cross-toolchain (as user lfs)
sudo ./scripts/chroot.sh 4-chroot-tools.sh
sudo ./scripts/chroot.sh 5-system.sh         # the longest stage
sudo ./scripts/chroot.sh 6-configure.sh      # asks for the root password
sudo ./scripts/chroot.sh 7-kernel-grub.sh
sudo ./scripts/chroot.sh 8-extras.sh
sudo ./scripts/umount.sh
```
</details>

**How long?**

| Machine | Stages 0–8 | Bonus |
|---|---|---|
| 8 fast cores (Ryzen 9 / i7 laptop) | about 3–5 h | about 1 h |
| 4 cores (typical school PC) | about 6–12 h | about 2 h |

Nearly all of it is stage 3 (the toolchain) and stage 5 (GCC alone is built three times).

### Step 5 — Bonus (optional)

Still in the Debian VM, after stage 8:

```sh
sudo ./scripts/10-bonus.sh        # Xorg, dwm, st, htop, sudo; asks a password for your user
sudo ./scripts/umount.sh
```

### Step 6 — First boot

Shut the build VM down, then create the VM you will boot and defend with:

| Setting | Value |
|---|---|
| Name / type | `ft_linux`, Linux, *Linux 2.6 / 3.x / 4.x (64-bit)* |
| CPUs / RAM | 2+ / 2–4 GB |
| Disk | **only `lfs.vdi`**, on SATA port 0 (*Use an existing virtual hard disk*). Detach it from the build VM first: a disk can't be attached to both |
| System | **EFI off** |
| Display | Graphics controller **VMSVGA**, 3D acceleration off |
| Network | **NAT** |

Start it: GRUB appears, then the boot messages, then a login prompt. Log in as
`root` and run the self-test:

```sh
/sources/ft_linux/scripts/9-verify.sh --screen
```

It checks every rule of the subject and rehearses the screen install the
evaluator will ask for. Then download `ft_linux_basic.sh` and
`ft_linux_others.sh` from the correction page on the intra and run them too.

To change something, attach `lfs.vdi` to the build VM again, fix the script,
run that stage again (`sudo ./scripts/run-all.sh <N>`), and boot again.

### Step 7 — Freeze the disk and submit

When everything passes, **shut the VM down** (`poweroff`, never *Save state*)
and take the checksum. It is the last thing you do with the disk:

```powershell
# Windows, PowerShell, in the folder that holds lfs.vdi:
(Get-FileHash .\lfs.vdi -Algorithm SHA1).Hash.ToLower() | Out-File -Encoding ascii disk.sha1
```

```sh
# Linux or macOS:
./scripts/checksum.sh /path/to/lfs.vdi
```

Put `disk.sha1` in the repo, then commit and push it. From now on, don't boot
that disk until the evaluation: any boot changes it, and its checksum with it.
Back it up with a **plain file copy** (Explorer, `cp`) to an external drive.
VirtualBox's *Clone* or *Copy* writes a new disk ID into the file, which
changes its checksum.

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
