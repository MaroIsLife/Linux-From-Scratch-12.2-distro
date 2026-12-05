# =============================================================================
#  ft_linux — build configuration
#  Edit this file BEFORE running anything. Every script sources it.
# =============================================================================

# Your 42 login. Used for:
#   - the hostname                      (/etc/hostname)
#   - the kernel version suffix         (uname -r  ->  6.10.5-<login>)
#   - the kernel file name              (/boot/vmlinuz-6.10.5-<login>)
LOGIN="mougnou"

# Name shown in /etc/os-release and at the login prompt.
DISTRO_NAME="${LOGIN}_linux"

# The SECOND virtual disk of the VM: the one that becomes your distro.
# WARNING: 1-partition.sh ERASES this disk. Check it with `lsblk` first.
LFS_DISK="/dev/sdb"

# Partition sizes (the root partition takes the rest of the disk).
BOOT_SIZE="512M"
SWAP_SIZE="2G"

# Where the new system is mounted on the host while you build it.
LFS_MOUNT="/mnt/lfs"

# LFS book version this kit follows (SysVinit edition).
# The build commands are written for this exact version: don't change it
# unless you also check every command against the new book.
LFS_VERSION="12.2"
LFS_DL_URL="https://www.linuxfromscratch.org/lfs/downloads/${LFS_VERSION}"
LFS_MIRROR="https://ftp.osuosl.org/pub/lfs/lfs-packages/${LFS_VERSION}"

# Extra packages (from BLFS): the evaluator wants to see the system download
# and install software by itself, which needs HTTPS-capable tools.
WGET_URL="https://ftp.gnu.org/gnu/wget/wget-1.24.5.tar.gz"
CURL_URL="https://curl.se/download/curl-8.9.1.tar.xz"
GIT_URL="https://www.kernel.org/pub/software/scm/git/git-2.46.0.tar.xz"
CACERT_URL="https://curl.se/ca/cacert.pem"

# Timezone (a path under /usr/share/zoneinfo).
TIMEZONE="UTC"

# Network. These defaults are VirtualBox "NAT" mode, which always gives the
# guest 10.0.2.15, with the gateway at 10.0.2.2 and DNS at 10.0.2.3.
NET_IFACE="eth0"
NET_IP="10.0.2.15"
NET_PREFIX="24"
NET_BROADCAST="10.0.2.255"
NET_GATEWAY="10.0.2.2"
NET_DNS="10.0.2.3"
NET_DNS2="1.1.1.1"

# 1 = run the test suites (make check). Much slower; failures are logged only.
RUN_TESTS=0

# 1 = also print every package's build output live on the terminal.
# 0 = one line per package; the full output is only in /mnt/lfs/sources/logs/.
VERBOSE=1
