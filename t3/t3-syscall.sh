#!/usr/bin/env bash
# T3: add a system call to Linux 6.6, build the kernel, test it in QEMU.
#
# My system call:  long lab_hello(int x)
#   - prints "lab_hello: called by PID <pid> with x=<x>" in the kernel log (pr_info)
#   - returns 2 * x
#   - number 453 on 32-bit ARM (arch/arm/tools/syscall.tbl)
#
# Usage:   ./t3/t3-syscall.sh arm     # ARMv7 kernel (BBB CPU family), my T2 toolchain, QEMU vexpress-a9: syscall test
#          ./t3/t3-syscall.sh x86     # x86_64 kernel from the same tree, QEMU + KVM: boots to a BusyBox shell
#
# Layout:
#   t3/linux-6.6/                    kernel source, tag v6.6.164 + my change (git, ignored by the repo)
#   t3/patches/lab_hello-6.6.164.patch   my change, saved from the kernel tree (committed)
#   t3/build/qemu-arm/  t3/build/x86_64/ out-of-tree build folders (O=), one per architecture
#   t3/tests/test_lab_hello.c        user program: syscall(453, 21), expects 42
#   t3/tests/init.c                  tiny /init: runs the test, then powers the VM off
#   t3/build/rootfs/                 x86 BusyBox initramfs (init script + busybox)
#
# The new kernel is never installed on the PC: it only boots inside QEMU.
# Safe to run again: clone once, patch once, make only rebuilds what changed.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

TARGET="${1:-}"
[[ $TARGET == bbb ]] && TARGET=arm
KTAG=v6.6.164
KURL=https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git
T3="$REPO/t3"
KSRC="$T3/linux-6.6"
PATCH="$T3/patches/lab_hello-6.6.164.patch"

case "$TARGET" in
    arm)
        set_board bbb
        need_toolchain
        BUILD="$T3/build/qemu-arm"
        MAKE_ARGS=(ARCH=arm CROSS_COMPILE="$TUPLE-")
        DEFCONFIG=multi_v7_defconfig       # covers QEMU vexpress AND the BBB (AM335x) in one kernel
        KIMAGE=arch/arm/boot/zImage
        MAKE_TARGETS=(zImage dtbs)
        QEMU_SYS=qemu-system-arm
        ;;
    x86)
        BUILD="$T3/build/x86_64"
        MAKE_ARGS=(ARCH=x86_64)
        DEFCONFIG=x86_64_defconfig
        KIMAGE=arch/x86/boot/bzImage
        MAKE_TARGETS=(bzImage)
        QEMU_SYS=qemu-system-x86_64
        ;;
    rpi4)
        die "lab_hello is only registered for 32-bit ARM so far. For the Pi 4 (arm64, kernel 6.6) it must also be
       added to include/uapi/asm-generic/unistd.h. Not done yet."
        ;;
    *)
        die "target must be arm (or bbb) or x86 (got '$TARGET')"
        ;;
esac

need_cmds git make gcc flex bison bc cpio "$QEMU_SYS"
MAKE_ARGS+=(O="$BUILD" -j"$JOBS")

# ---------------------------------------------------------------------------
step "1. Kernel source: Linux $KTAG in t3/linux-6.6"
# ---------------------------------------------------------------------------
if [[ -d "$KSRC/.git" ]]; then
    ok "already cloned: $(make -s -C "$KSRC" kernelversion)"
else
    run git clone --depth 1 -b "$KTAG" "$KURL" "$KSRC"
fi

# ---------------------------------------------------------------------------
step "2. My system call in the kernel"
# ---------------------------------------------------------------------------
cd "$KSRC"
if grep -q "lab_hello" arch/arm/tools/syscall.tbl; then
    ok "lab_hello already in the tree"
    # Keep the repo's patch up to date with what is really in the tree.
    mkdir -p "$T3/patches"
    git diff "$KTAG" -- arch/arm/tools/syscall.tbl include/linux/syscalls.h kernel/sys.c > "$PATCH"
    ok "saved t3/patches/$(basename "$PATCH")"
else
    [[ -f "$PATCH" ]] || die "no lab_hello in the tree and no t3/patches/$(basename "$PATCH")"
    run git apply "$PATCH"
    ok "patch applied"
fi
echo "  Where the system call lives:"
grep -n "lab_hello" arch/arm/tools/syscall.tbl include/linux/syscalls.h kernel/sys.c | sed 's/^/    /'

# ---------------------------------------------------------------------------
step "3. Build the kernel ($DEFCONFIG, $JOBS jobs) into ${BUILD#"$REPO"/}"
# ---------------------------------------------------------------------------
check_memory
mkdir -p "$BUILD"
[[ -f "$BUILD/.config" ]] || run make "${MAKE_ARGS[@]}" "$DEFCONFIG"
LOG="$T3/build/$(basename "$BUILD")-build.log"
printf '  $ make %s %s 2>&1 | tee %s\n' "${MAKE_ARGS[*]}" "${MAKE_TARGETS[*]}" "${LOG#"$REPO"/}"
make "${MAKE_ARGS[@]}" "${MAKE_TARGETS[@]}" 2>&1 | tee "$LOG"
[[ -f "$BUILD/$KIMAGE" ]] || die "no $KIMAGE, read the first error in ${LOG#"$REPO"/}"
echo "  Is the syscall linked into the kernel?"
grep "sys_lab_hello" "$BUILD/System.map" | sed 's/^/    /' || die "sys_lab_hello not in System.map"

# ---------------------------------------------------------------------------
step "4. Root filesystem for the test (initramfs)"
# ---------------------------------------------------------------------------
if [[ $TARGET == arm ]]; then
    # Two static ARM programs: /init (runs the test, powers off) and the test itself.
    RD="$T3/build/initramfs-arm"
    mkdir -p "$RD"
    run "$TUPLE-gcc" -Wall -O2 -static -o "$RD/test_lab_hello" "$T3/tests/test_lab_hello.c"
    run "$TUPLE-gcc" -Wall -O2 -static -o "$RD/init"           "$T3/tests/init.c"
    file "$RD/test_lab_hello" | sed 's/^/    /'
    INITRD="$T3/build/initramfs-arm.cpio"
    (cd "$RD" && printf 'init\ntest_lab_hello\n' | cpio -o -H newc --quiet) > "$INITRD"
else
    # x86: my BusyBox initramfs (build/rootfs/init = shell script, then a shell)
    INITRD="$T3/build/rootfs.cpio.gz"
    if [[ ! -f "$INITRD" ]]; then
        (cd "$T3/build/rootfs" && find . | cpio -o -H newc --quiet) | gzip > "$INITRD"
    fi
fi
ok "initramfs: ${INITRD#"$REPO"/}"

# ---------------------------------------------------------------------------
step "5. Boot in QEMU"
# ---------------------------------------------------------------------------
QEMU_LOG="$T3/qemu-$TARGET.log"
if [[ $TARGET == arm ]]; then
    echo "  Expected: 'lab_hello: called by PID 1... x=21', 'Returned value: 42', 'SUCCESS'"
    QEMU_ARGS=(-M vexpress-a9 -m 256M -nographic -no-reboot
               -kernel "$BUILD/$KIMAGE"
               -dtb "$BUILD/arch/arm/boot/dts/arm/vexpress-v2p-ca9.dtb"
               -initrd "$INITRD"
               -append "console=ttyAMA0 rdinit=/init panic=-1")
else
    echo "  Expected: 'Kernel successfully booted!' and a BusyBox shell. Type 'exit' or Ctrl+A then X to quit."
    QEMU_ARGS=(-m 512M -nographic -no-reboot -kernel "$BUILD/$KIMAGE" -initrd "$INITRD"
               -append "console=ttyS0 panic=-1")
    [[ -w /dev/kvm ]] && QEMU_ARGS+=(-enable-kvm -cpu host)
fi
printf '  $ %s %s\n' "$QEMU_SYS" "${QEMU_ARGS[*]}"
"$QEMU_SYS" "${QEMU_ARGS[@]}" 2>&1 | tee "$QEMU_LOG"

if [[ $TARGET == arm ]]; then
    grep -q "SUCCESS: lab_hello works" "$QEMU_LOG" \
        && ok "T3 done: lab_hello(21) returned 42 inside QEMU" \
        || die "no 'SUCCESS' line, read t3/qemu-$TARGET.log"
else
    grep -q "Kernel successfully booted" "$QEMU_LOG" \
        && ok "T3 x86: my 6.6 kernel boots in QEMU" \
        || die "the init script did not run, read t3/qemu-$TARGET.log"
fi
