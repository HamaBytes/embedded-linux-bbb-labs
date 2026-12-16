#!/usr/bin/env bash
# T3: add a "helloworld" system call to Linux 6.6, build the kernel, test it in QEMU.
#
# Usage:   ./t3/t3-syscall.sh x86      # graded version (teacher-approved): x86_64, QEMU + KVM
#          ./t3/t3-syscall.sh bbb      # bonus: ARMv7 kernel, my T2 toolchain, QEMU vexpress-a9
#          ./t3/t3-syscall.sh rpi4     # bonus: AArch64 kernel, my T2 toolchain, QEMU virt
#
# Inputs (in t3/):
#   0001-helloworld-syscall-x86_64.patch   my kernel change for x86_64
#   0002-helloworld-syscall-arm.patch      same syscall for 32-bit ARM   (bbb)
#   0003-helloworld-syscall-arm64.patch    same syscall for AArch64      (rpi4)
#   program.c                              user program: syscall(454), then power off
#
# The new kernel is never installed on the PC: it only boots inside QEMU.
# Safe to run again: the kernel is cloned once, the patch is applied once, make only rebuilds what changed.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

TARGET="${1:-}"
KBRANCH=linux-6.6.y
KURL=https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git
T3="$REPO/t3"

case "$TARGET" in
    x86)
        KARCH=x86_64
        CROSS=""
        CC_USER=gcc
        PATCH="$T3/0001-helloworld-syscall-x86_64.patch"
        KSRC="$T3/linux-6.6"                       # same folder as in my T3 guide
        DEFCONFIG=x86_64_defconfig
        KIMAGE=arch/x86/boot/bzImage
        MAKE_TARGETS=(bzImage)
        QEMU_SYS=qemu-system-x86_64
        ;;
    bbb|rpi4)
        set_board "$TARGET"
        need_toolchain
        KARCH="$ARCH"
        CROSS="$TUPLE-"
        CC_USER="$TUPLE-gcc"
        KSRC="$T3/linux-6.6-$TARGET"               # separate tree per architecture
        if [[ $TARGET == bbb ]]; then
            PATCH="$T3/0002-helloworld-syscall-arm.patch"
            DEFCONFIG=vexpress_defconfig           # QEMU has no BeagleBone model, vexpress-a9 is close
            KIMAGE=arch/arm/boot/zImage
            MAKE_TARGETS=(zImage dtbs)
            QEMU_SYS=qemu-system-arm
        else
            PATCH="$T3/0003-helloworld-syscall-arm64.patch"
            DEFCONFIG=defconfig                    # big arm64 config: expect a long build
            KIMAGE=arch/arm64/boot/Image
            MAKE_TARGETS=(Image)
            QEMU_SYS=qemu-system-aarch64
        fi
        ;;
    *)
        die "target must be x86, bbb or rpi4 (got '$TARGET')"
        ;;
esac

need_cmds git make gcc flex bison bc cpio "$QEMU_SYS" "$CC_USER"
MAKE_ARGS=(ARCH="$KARCH" -j"$JOBS")
[[ -n "$CROSS" ]] && MAKE_ARGS+=(CROSS_COMPILE="$CROSS")

# ---------------------------------------------------------------------------
step "1. Kernel source: Linux 6.6 LTS in ${KSRC#"$REPO"/}"
# ---------------------------------------------------------------------------
if [[ -d "$KSRC/.git" ]]; then
    ok "already cloned: $(make -s -C "$KSRC" kernelversion)"
else
    run git clone --depth 1 -b "$KBRANCH" "$KURL" "$KSRC"
fi

# ---------------------------------------------------------------------------
step "2. Apply my syscall patch"
# ---------------------------------------------------------------------------
cd "$KSRC"
if [[ ! -f "$PATCH" ]]; then
    if [[ -d helloworld ]]; then
        # The change was typed by hand in the tree: save it as a patch so it is in the repo.
        git add -N helloworld
        git diff > "$PATCH"
        ok "saved the hand-made change as ${PATCH#"$REPO"/}"
    else
        die "${PATCH#"$REPO"/} not found and no helloworld/ in the tree. Write the change first (see course guide), then run again."
    fi
elif git apply --reverse --check "$PATCH" 2>/dev/null; then
    ok "patch already applied"
else
    run git apply --check "$PATCH"
    run git apply "$PATCH"
    ok "patch applied"
fi
echo "  Files changed by the patch:"
git add -N helloworld 2>/dev/null || true
git diff --stat | sed 's/^/  /'

# ---------------------------------------------------------------------------
step "3. Build the kernel ($DEFCONFIG, $JOBS jobs)"
# ---------------------------------------------------------------------------
check_memory
if [[ ! -f .config ]]; then
    run make "${MAKE_ARGS[@]}" "$DEFCONFIG"
fi
printf '  $ make %s %s 2>&1 | tee %s\n' "${MAKE_ARGS[*]}" "${MAKE_TARGETS[*]}" "../build-$TARGET.log"
make "${MAKE_ARGS[@]}" "${MAKE_TARGETS[@]}" 2>&1 | tee "$T3/build-$TARGET.log"
[[ -f "$KIMAGE" ]] || die "no $KIMAGE after the build, read the first error in t3/build-$TARGET.log"
echo "  Is my syscall inside the kernel?"
grep -i helloworld System.map | sed 's/^/  /' || die "sys_helloworld not in System.map"

# ---------------------------------------------------------------------------
step "4. Test program as /init of a tiny initramfs"
# ---------------------------------------------------------------------------
[[ -f "$T3/program.c" ]] || die "t3/program.c not found"
INITRD_DIR="$T3/rootfs-$TARGET"
mkdir -p "$INITRD_DIR"
# -static: the initramfs has no C library, the program must carry its own
run "$CC_USER" -Wall -O2 -static -o "$INITRD_DIR/init" "$T3/program.c"
file "$INITRD_DIR/init" | sed 's/^/  /'
(cd "$INITRD_DIR" && echo init | cpio -o -H newc --quiet) > "$T3/initramfs-$TARGET.cpio"
ok "initramfs-$TARGET.cpio ready"

# ---------------------------------------------------------------------------
step "5. Boot my kernel in QEMU (expect 'Hello World.' then 'returned 0')"
# ---------------------------------------------------------------------------
echo "  If QEMU hangs: Ctrl+A then X"
QEMU_ARGS=(-nographic -no-reboot -initrd "$T3/initramfs-$TARGET.cpio")
case "$TARGET" in
    x86)
        # KVM runs the guest directly on the CPU: only possible because guest and host are both x86_64
        if [[ -w /dev/kvm ]]; then
            QEMU_ARGS+=(-enable-kvm -cpu host)
        else
            warn "/dev/kvm not usable, QEMU will emulate (slower)"
        fi
        QEMU_ARGS+=(-m 512M -kernel "$KSRC/$KIMAGE" -append "console=ttyS0 rdinit=/init")
        ;;
    bbb)
        QEMU_ARGS+=(-M vexpress-a9 -m 256M -kernel "$KSRC/$KIMAGE"
                    -dtb "$KSRC/arch/arm/boot/dts/arm/vexpress-v2p-ca9.dtb"
                    -append "console=ttyAMA0 rdinit=/init")
        ;;
    rpi4)
        QEMU_ARGS+=(-M virt -cpu cortex-a72 -m 512M -kernel "$KSRC/$KIMAGE"
                    -append "console=ttyAMA0 rdinit=/init")
        ;;
esac
printf '  $ %s %s\n' "$QEMU_SYS" "${QEMU_ARGS[*]}"
"$QEMU_SYS" "${QEMU_ARGS[@]}" 2>&1 | tee "$T3/qemu-$TARGET.log"

if grep -q "Hello World" "$T3/qemu-$TARGET.log" && grep -q "returned 0" "$T3/qemu-$TARGET.log"; then
    ok "T3 done for $TARGET: the kernel printed Hello World and the syscall returned 0"
else
    die "did not see 'Hello World' and 'returned 0', read t3/qemu-$TARGET.log"
fi
