#!/bin/bash
# =============================================================================
#  Step 0 — check that the HOST Linux has every tool LFS needs (LFS ch. 2.2)
#  Run on the host:  sudo ./scripts/0-host-check.sh [--install]
#
#  --install : first apt-installs everything LFS needs (Debian/Ubuntu only)
#              and points /bin/sh to bash, then runs the checks.
# =============================================================================
ON_HOST=1
source "$(dirname "$0")/lib.sh"

if [ "${1-}" = "--install" ]; then
    need_root
    command -v apt-get >/dev/null || die "--install only knows apt (Debian/Ubuntu)"
    info "Installing the host build dependencies"
    apt-get update
    apt-get install -y build-essential bison gawk texinfo python3 m4 patch \
        xz-utils wget bzip2 gzip tar diffutils findutils file tmux
    # Debian points /bin/sh at dash; several LFS packages expect bash.
    ln -sfv bash /bin/sh
    # yacc must be bison (Debian's bison doesn't always provide the name).
    command -v yacc >/dev/null || ln -sfv "$(command -v bison)" /usr/local/bin/yacc
    echo
fi

set +e +o pipefail      # this script counts errors itself instead of stopping
LC_ALL=C
export PATH=/usr/bin:/usr/sbin:/bin:/sbin
errors=0

# ver_check <description> <command> <minimum-version>
ver_check() {
    if ! type -p "$2" &>/dev/null; then
        echo "${c_red}  ✗${c_off} $1 ($2) — NOT FOUND"; errors=$((errors + 1)); return
    fi
    local v
    v=$("$2" --version 2>&1 | grep -E -o '[0-9]+\.[0-9.]+[a-z]*' | head -n1)
    if printf '%s\n' "$3" "$v" | sort --version-sort --check &>/dev/null; then
        ok "$1 $v (>= $3)"
    else
        echo "${c_red}  ✗${c_off} $1 $v is TOO OLD (need >= $3)"; errors=$((errors + 1))
    fi
}

# alias_check <command> <name>: is <command> really <name>? (awk = GNU awk, yacc = bison)
alias_check() {
    if "$1" --version 2>&1 | grep -qi "$2"; then
        ok "$1 is $2"
    else
        echo "${c_red}  ✗${c_off} $1 is NOT $2"; errors=$((errors + 1))
    fi
}

info "Host tools"
ver_check Coreutils sort      8.1
ver_check Bash      bash      3.2
ver_check Binutils  ld        2.13.1
ver_check Bison     bison     2.7
ver_check Diffutils diff      2.8.1
ver_check Findutils find      4.2.31
ver_check Gawk      gawk      4.0.1
ver_check GCC       gcc       5.2
ver_check "GCC (C++)" g++     5.2
ver_check Grep      grep      2.5.1a
ver_check Gzip      gzip      1.3.12
ver_check M4        m4        1.4.10
ver_check Make      make      4.0
ver_check Patch     patch     2.5.4
ver_check Perl      perl      5.8.8
ver_check Python    python3   3.4
ver_check Sed       sed       4.1.5
ver_check Tar       tar       1.22
ver_check Texinfo   texi2any  5.0
ver_check Xz        xz        5.0.0
ver_check Wget      wget      1.0

info "Host kernel"
kver=$(uname -r | grep -E -o '^[0-9.]+')
if printf '%s\n' 4.19 "$kver" | sort --version-sort --check &>/dev/null; then
    ok "Linux kernel $kver (>= 4.19)"
else
    echo "${c_red}  ✗${c_off} host kernel $kver is too old"; errors=$((errors + 1))
fi

info "Aliases"
alias_check awk  GNU
alias_check yacc Bison
if [ "$(readlink -f /bin/sh)" = "$(readlink -f "$(command -v bash)")" ]; then
    ok "sh is Bash"
else
    echo "${c_red}  ✗${c_off} /bin/sh is NOT bash (on Debian/Ubuntu: sudo ln -sf bash /bin/sh)"
    errors=$((errors + 1))
fi

info "Compiler works"
tmp=$(mktemp -d)
echo 'int main(){}' > "$tmp/t.cpp"
if g++ -o "$tmp/t" "$tmp/t.cpp" && "$tmp/t"; then ok "g++ compiles and runs"
else echo "${c_red}  ✗${c_off} g++ does NOT work"; errors=$((errors + 1)); fi
rm -rf "$tmp"

info "CPU / RAM"
echo "  cores: $(nproc)   RAM: $(free -h | awk '/Mem:/{print $2}')   arch: $(uname -m)"
[ "$(uname -m)" = x86_64 ] || warn "this kit is written for x86_64 hosts"

info "Target disk ($LFS_DISK)"
if [ -b "$LFS_DISK" ]; then
    lsblk "$LFS_DISK"
else
    echo "${c_red}  ✗${c_off} $LFS_DISK does not exist — add a 2nd disk to the VM or fix LFS_DISK in config.sh"
    errors=$((errors + 1))
fi

echo
if [ $errors -eq 0 ]; then
    ok "Host is ready."
else
    cat <<EOF
${c_red}$errors problem(s) found.${c_off}
On Debian/Ubuntu most are fixed with:
  sudo apt update
  sudo apt install build-essential bison gawk texinfo python3 m4 patch xz-utils wget
  sudo ln -sf bash /bin/sh
  sudo ln -sf bison /usr/bin/yacc      # only if 'yacc is NOT Bison'
EOF
    exit 1
fi
