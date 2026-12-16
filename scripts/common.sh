# scripts/common.sh: helpers shared by the tN/*.sh scripts.
# Not run on its own: each task script does `source "$REPO/scripts/common.sh"`.

# ---------------------------------------------------------------------------
# Settings you may override from the command line, for example:
#   JOBS=2 ./t4/t4-buildroot.sh bbb
# ---------------------------------------------------------------------------
JOBS="${JOBS:-4}"                      # 15 GB RAM: 4 jobs max, a -j17 build once froze the PC
XTOOLS="${XTOOLS:-$HOME/x-tools}"      # where crosstool-NG installs the toolchains
WORK="${WORK:-$HOME/el-work}"          # big source trees and builds live here, outside the repo

# STM32CubeCLT puts its own `make` before /usr/bin in PATH. Kernel, Buildroot and
# crosstool-NG expect GNU make from the distro, so /usr/bin goes first again.
export PATH="/usr/bin:$PATH"

# Colours only when printing to a terminal.
if [[ -t 1 ]]; then
    C_STEP=$'\e[1;34m'; C_OK=$'\e[1;32m'; C_WARN=$'\e[1;33m'; C_ERR=$'\e[1;31m'; C_OFF=$'\e[0m'
else
    C_STEP=""; C_OK=""; C_WARN=""; C_ERR=""; C_OFF=""
fi

step() { printf '\n%s==> %s%s\n' "$C_STEP" "$*" "$C_OFF"; }
ok()   { printf '%s[ok]%s %s\n' "$C_OK" "$C_OFF" "$*"; }
warn() { printf '%s[warn]%s %s\n' "$C_WARN" "$C_OFF" "$*" >&2; }
die()  { printf '%s[error]%s %s\n' "$C_ERR" "$C_OFF" "$*" >&2; exit 1; }

# Print a command, then run it. Used for the commands worth seeing in a demo.
run() { printf '  $ %s\n' "$*"; "$@"; }

# The board decides the CPU, the toolchain and the QEMU binary.
#   bbb  = BeagleBone Black, TI AM335x, Cortex-A8, ARMv7 32-bit, hard-float
#   rpi4 = Raspberry Pi 4,   BCM2711,   Cortex-A72, ARMv8 64-bit (AArch64)
set_board() {
    BOARD="${1:-}"
    case "$BOARD" in
        bbb)
            ARCH=arm
            TUPLE=arm-cortex_a8-linux-gnueabihf      # my T2 toolchain
            DISTRO_CC=arm-linux-gnueabihf-gcc         # Ubuntu package, used in T1
            DISTRO_SYSROOT=/usr/arm-linux-gnueabihf
            QEMU_USER=qemu-arm
            ;;
        rpi4)
            ARCH=arm64
            TUPLE=aarch64-rpi4-linux-gnu
            DISTRO_CC=aarch64-linux-gnu-gcc
            DISTRO_SYSROOT=/usr/aarch64-linux-gnu
            QEMU_USER=qemu-aarch64
            ;;
        *)
            die "board must be 'bbb' or 'rpi4' (got '${BOARD}')"
            ;;
    esac
    TOOLCHAIN_BIN="$XTOOLS/$TUPLE/bin"
}

# Stop early with the apt line to type, instead of failing halfway through a build.
need_cmds() {
    local missing=() c
    for c in "$@"; do
        command -v "$c" >/dev/null 2>&1 || missing+=("$c")
    done
    if ((${#missing[@]})); then
        die "missing command(s): ${missing[*]}. Install the package(s) that provide them (see README, 'Host setup')."
    fi
}

# My own toolchain from T2 must exist before T3 (ARM) and T4 can use it.
need_toolchain() {
    [[ -x "$TOOLCHAIN_BIN/$TUPLE-gcc" ]] \
        || die "toolchain $TUPLE not found in $XTOOLS. Build it first: ./t2/t2-toolchain.sh $BOARD"
    export PATH="$TOOLCHAIN_BIN:$PATH"
}

# Warn when the PC is short on memory before a big build.
check_memory() {
    local avail_gb
    avail_gb=$(awk '/MemAvailable/ { printf "%d", $2 / 1024 / 1024 }' /proc/meminfo)
    if ((avail_gb < 6)); then
        warn "only ${avail_gb} GB RAM available. Stop Docker containers and big apps first (docker ps)."
        warn "Continuing in 10 s, Ctrl+C to stop."
        sleep 10
    else
        ok "${avail_gb} GB RAM available, building with $JOBS jobs"
    fi
}
