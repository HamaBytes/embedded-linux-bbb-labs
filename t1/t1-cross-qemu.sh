#!/usr/bin/env bash
# T1: cross-compile a C program for ARM and run it with QEMU user mode.
#
# Usage:   ./t1/t1-cross-qemu.sh <bbb|rpi4>
# Needs:   gcc, the distro cross-compiler and qemu-user (see README, "Host setup")
#
# What it shows, step by step:
#   1. the same hello.c built 3 ways: native x86-64, ARM dynamic, ARM static
#   2. `file` proves which CPU each binary is for
#   3. QEMU user mode runs the ARM binaries on the x86 PC
#   4. a dynamic ARM binary needs the ARM C library (-L), a static one does not
#
# Safe to run again: it only rebuilds into t1/build-<board>/.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

set_board "${1:-}"
need_cmds gcc "$DISTRO_CC" "$QEMU_USER" file

SRC="$REPO/t1/hello.c"
OUT="$REPO/t1/build-$BOARD"
mkdir -p "$OUT"

# hello.c is part of the repo. Write a default one only if it is missing.
if [[ ! -f "$SRC" ]]; then
    warn "t1/hello.c not found, writing a default one"
    cat > "$SRC" <<'EOF'
#include <stdio.h>

int main(void)
{
#if defined(__aarch64__)
    const char *cpu = "ARMv8 64-bit (AArch64)";
#elif defined(__arm__)
    const char *cpu = "ARMv7 32-bit";
#elif defined(__x86_64__)
    const char *cpu = "x86-64";
#else
    const char *cpu = "unknown CPU";
#endif
    printf("Hello world! Built for %s\n", cpu);
    return 0;
}
EOF
fi

step "1. Build the same source 3 ways"
run gcc            -Wall -O2 -o "$OUT/hello_native"      "$SRC"
run "$DISTRO_CC"   -Wall -O2 -o "$OUT/hello_arm"         "$SRC"
run "$DISTRO_CC"   -Wall -O2 -static -o "$OUT/hello_arm_static" "$SRC"

step "2. What CPU is each binary for?"
file "$OUT"/hello_native "$OUT"/hello_arm "$OUT"/hello_arm_static
ls -lh "$OUT"/hello_arm "$OUT"/hello_arm_static | awk '{ print "  size", $5, $9 }'
echo "  -> the static binary is much bigger: the C library is copied inside it."

step "3. Native binary runs directly"
run "$OUT/hello_native"

step "4. ARM binaries need QEMU (user mode: one program, not a whole system)"
echo "  Dynamic binary: QEMU must find the ARM loader and libc, given with -L"
run "$QEMU_USER" -L "$DISTRO_SYSROOT" "$OUT/hello_arm"
echo "  Static binary: everything is inside, no -L needed"
run "$QEMU_USER" "$OUT/hello_arm_static"

step "5. Why ./hello_arm may also work without typing qemu"
BINFMT="/proc/sys/fs/binfmt_misc/$QEMU_USER"
if [[ -f "$BINFMT" ]]; then
    echo "  $BINFMT exists: the kernel hands ARM binaries to QEMU by itself (binfmt_misc)."
    grep -E '^(enabled|interpreter)' "$BINFMT" | sed 's/^/  /'
else
    echo "  No binfmt_misc entry: running ./hello_arm directly would fail with 'Exec format error'."
fi

step "6. Full-system QEMU (next tasks)"
if command -v qemu-system-arm >/dev/null 2>&1; then
    echo "  qemu-system-arm has no BeagleBone model. ARM boards it can emulate (excerpt):"
    qemu-system-arm -M help | grep -E 'vexpress-a9|virt ' | sed 's/^/  /' || true
else
    warn "qemu-system-arm not installed (needed for the ARM part of T3)"
fi

ok "T1 done for $BOARD. Binaries are in ${OUT#"$REPO"/}/"
