#!/bin/bash
# =============================================================================
#  Shared helpers. Sourced by every script, on the host AND inside the chroot.
#
#  Before sourcing:
#    - on the host, scripts set  LFS=/mnt/lfs
#    - inside the chroot, LFS is empty, so "$LFS/sources" == "/sources"
# =============================================================================

set -eE -o pipefail

# set -e stops a script at the first failing command, but silently. This trap
# says which command failed and where. It only fires while set -e is active,
# so commands whose failure is expected and handled stay quiet.
_on_err() {   # _on_err <exit-code> <command> <line> <file>
    if [[ $- == *e* ]]; then
        printf '\033[1;31mERROR:\033[0m command failed (exit %s) in %s line %s: %s\n' \
            "$1" "${4##*/}" "$3" "$2" >&2
    fi
    return "$1"   # keep the original exit code, so the failure still counts
}
trap '_on_err $? "$BASH_COMMAND" $LINENO "${BASH_SOURCE[0]}"' ERR

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$LIB_DIR")"
# shellcheck source=../config.sh
source "$REPO_DIR/config.sh"

# Host-side scripts set ON_HOST=1 before sourcing this file.
if [ "${ON_HOST:-0}" = 1 ]; then
    LFS="$LFS_MOUNT"
    export LFS
fi

SRC="${LFS-}/sources"           # all tarballs + patches
BUILD_DIR="$SRC/build"          # temporary extraction dirs
LOG_DIR="$SRC/logs"             # one log file per package
STAMP_DIR="$SRC/.stamps"        # "this step is done" markers (lets you resume)
STAGE="${STAGE:-misc}"          # prefix for logs/stamps, set by each script

c_blue=$'\e[1;34m'; c_green=$'\e[1;32m'; c_red=$'\e[1;31m'; c_yel=$'\e[1;33m'; c_off=$'\e[0m'
# print a blue step title
info() { echo "${c_blue}==>${c_off} $*"; }
# print a green success line
ok()   { echo "${c_green}  ✓${c_off} $*"; }
# print a yellow warning (the script goes on)
warn() { echo "${c_yel}  !${c_off} $*"; }
# print a red error and stop the script
die()  { echo "${c_red}ERROR:${c_off} $*" >&2; exit 1; }

# stop unless the script runs as root
need_root() { [ "$(id -u)" = 0 ] || die "run this as root (sudo $0)"; }

# stop if LOGIN in config.sh was never set
check_login() {
    [ -n "$LOGIN" ] && [ "$LOGIN" != "CHANGE_ME" ] || die "set LOGIN in config.sh first"
}

# Partition names: /dev/sdb -> /dev/sdb1 ; /dev/nvme0n1 -> /dev/nvme0n1p1
part() {
    case "$LFS_DISK" in
        *[0-9]) echo "${LFS_DISK}p$1" ;;
        *)      echo "${LFS_DISK}$1" ;;
    esac
}
BOOT_PART="$(part 1)"
SWAP_PART="$(part 2)"
ROOT_PART="$(part 3)"

# src <glob>: absolute path of the ONE file in $SRC matching <glob>
# (case-insensitive, so "markupsafe-*" also finds "MarkupSafe-*").
src() {
    local f
    f="$(find "$SRC" -maxdepth 1 -type f -iname "$1" ! -name '*.patch' | sort | tail -n1)"
    [ -n "$f" ] || die "no source matching '$1' in $SRC (did 2-prepare.sh download everything?)"
    echo "$f"
}

# patchfile <glob>: absolute path of a patch in $SRC
patchfile() {
    local f
    f="$(find "$SRC" -maxdepth 1 -type f -iname "$1" | sort | tail -n1)"
    [ -n "$f" ] || die "no patch matching '$1' in $SRC"
    echo "$f"
}

# ver <glob>: version number taken from a tarball name.
#   gcc-14.2.0.tar.xz -> 14.2.0   expect5.45.4.tar.gz -> 5.45.4
ver() {
    basename "$(src "$1")" | sed -E 's/^[A-Za-z_+-]*-?([0-9][0-9.]*[0-9]).*/\1/'
}

# tests: run a test-suite command only if RUN_TESTS=1, and never fail the build.
tests() {
    if [ "${RUN_TESTS:-0}" = 1 ]; then
        echo "---- running tests: $* ----"
        "$@" || echo "---- (some tests failed; see above) ----"
    fi
    return 0
}

# create the build, log and stamp folders if they are missing
_mkdirs() { mkdir -p "$BUILD_DIR" "$LOG_DIR" "$STAMP_DIR"; }

# _run <name> <function> <dir>: run <function> in <dir>, output to the log.
# The subshell is NOT run inside an `if`: set -e would be ignored there.
_run() {
    local name="$1" fn="$2" dir="$3" log="$LOG_DIR/${STAGE}-$1.log" rc start=$SECONDS
    set +e
    if [ "${VERBOSE:-0}" = 1 ]; then
        # show the compiler output live AND keep it in the log
        ( set -e; cd "$dir"; "$fn" ) 2>&1 | tee "$log"
        rc=${PIPESTATUS[0]}
    else
        ( set -e; cd "$dir"; "$fn" ) > "$log" 2>&1
        rc=$?
    fi
    set -e
    if [ $rc -ne 0 ]; then
        echo "${c_red}  ✗ $name FAILED${c_off} — last lines of $log:"
        tail -n 40 "$log"
        die "fix the problem, then re-run the same script: finished steps are skipped"
    fi
    ok "$name ($((SECONDS - start))s)"
}

# build <name> <tarball-glob> <function>
#   Extracts the tarball into a fresh dir, cd's into it, runs <function>,
#   logs everything to $LOG_DIR/<stage>-<name>.log, deletes the dir, marks done.
build() {
    local name="$1" glob="$2" fn="$3" tarball work dir
    local stamp="$STAMP_DIR/${STAGE}-${name}"
    _mkdirs
    if [ -f "$stamp" ]; then echo "  - $name (already done)"; return 0; fi
    tarball="$(src "$glob")"
    info "[$STAGE] $name  ($(basename "$tarball"))"
    work="$BUILD_DIR/$name"
    rm -rf "$work"; mkdir -p "$work"
    tar -xf "$tarball" -C "$work"
    dir="$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -n1)"
    [ -n "$dir" ] || dir="$work"
    _run "$name" "$fn" "$dir"
    rm -rf "$work"
    touch "$stamp"
}

# step <name> <function>: same as build, for steps that have no tarball.
step() {
    local name="$1" fn="$2" stamp="$STAMP_DIR/${STAGE}-$1"
    _mkdirs
    if [ -f "$stamp" ]; then echo "  - $name (already done)"; return 0; fi
    info "[$STAGE] $name"
    _run "$name" "$fn" "/"
    touch "$stamp"
}
