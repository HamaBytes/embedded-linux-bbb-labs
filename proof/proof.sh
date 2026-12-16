#!/usr/bin/env bash
# proof/proof.sh: prove that each task works, without rebuilding anything big.
#
# Usage:   ./proof/proof.sh t1 bbb        # one task, one board
#          ./proof/proof.sh t3 x86        # T3 targets: x86 | bbb | rpi4
#          ./proof/proof.sh t2 both       # both boards
#          ./proof/proof.sh all           # T1, T2, T4 on both boards + T3 on x86
#
# Every check prints PASS or FAIL. The whole output is saved to
#   proof/logs/<task>-<target>-<date>.txt
# Those log files are the evidence for the report: commit them.
#
# Run the tN scripts first: this script only checks their results
# (T1 and T2 rebuild a tiny hello program, it takes seconds).

set -uo pipefail     # no -e: a failed check must not stop the other checks

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

LOG_DIR="$REPO/proof/logs"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf '%s  PASS%s  %s\n' "$C_OK" "$C_OFF" "$*"; }
fail() { FAIL=$((FAIL + 1)); printf '%s  FAIL%s  %s\n' "$C_ERR" "$C_OFF" "$*"; }

# check "description" command...   -> PASS if the command succeeds
check() {
    local what="$1"; shift
    if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi
}

# expect "description" "pattern" "text"   -> PASS if the text matches the pattern
expect() {
    if grep -qE -- "$2" <<<"$3"; then pass "$1"; else fail "$1  (wanted: $2)"; fi
}

# show "label" "text"   -> print evidence, indented
show() { printf '        %s: %s\n' "$1" "$2"; }

header() {
    echo "=================================================================="
    echo " $*"
    echo " Date: $(date '+%Y-%m-%d %H:%M %Z')   Host: $(uname -srm)"
    echo " Repo: $(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo 'not committed yet')"
    echo "=================================================================="
}

# ===========================================================================
proof_t1() {
    set_board "$1"
    header "T1 proof: cross-compiling + QEMU user mode, board $BOARD"
    local src="$REPO/t1/hello.c"

    step "Tools installed"
    check "native gcc found" command -v gcc
    check "cross-compiler $DISTRO_CC found" command -v "$DISTRO_CC"
    check "$QEMU_USER found" command -v "$QEMU_USER"
    command -v "$DISTRO_CC" >/dev/null && show "$DISTRO_CC" "$("$DISTRO_CC" --version | head -1)"
    command -v "$QEMU_USER" >/dev/null && show "$QEMU_USER" "$("$QEMU_USER" --version | head -1)"
    check "t1/hello.c exists" test -f "$src"
    [[ -f "$src" ]] || return

    step "Build"
    check "native build"  gcc -O2 -o "$TMP/native" "$src"
    check "ARM dynamic build" "$DISTRO_CC" -O2 -o "$TMP/arm_dyn" "$src"
    check "ARM static build"  "$DISTRO_CC" -O2 -static -o "$TMP/arm_static" "$src"

    step "Binary format (file)"
    local f_native f_dyn f_static arch_re
    [[ $BOARD == bbb ]] && arch_re="ARM, EABI5" || arch_re="ARM aarch64"
    f_native="$(file -b "$TMP/native" 2>&1)";     show native "$f_native"
    f_dyn="$(file -b "$TMP/arm_dyn" 2>&1)";       show "ARM dynamic" "$f_dyn"
    f_static="$(file -b "$TMP/arm_static" 2>&1)"; show "ARM static" "$f_static"
    expect "native binary is x86-64" "x86-64" "$f_native"
    expect "dynamic binary is $arch_re" "$arch_re" "$f_dyn"
    expect "dynamic binary uses a loader (dynamically linked)" "dynamically linked" "$f_dyn"
    expect "static binary is $arch_re" "$arch_re" "$f_static"
    expect "static binary is statically linked" "statically linked" "$f_static"
    show "sizes" "dynamic $(stat -c %s "$TMP/arm_dyn") B, static $(stat -c %s "$TMP/arm_static") B"

    step "Run"
    local out
    out="$("$TMP/native" 2>&1)";                                   show native "$out"
    expect "native binary runs" "Hello" "$out"
    out="$("$QEMU_USER" -L "$DISTRO_SYSROOT" "$TMP/arm_dyn" 2>&1)"; show "$QEMU_USER -L" "$out"
    expect "ARM dynamic binary runs in QEMU with -L" "Hello" "$out"
    out="$("$QEMU_USER" "$TMP/arm_static" 2>&1)";                 show "$QEMU_USER" "$out"
    expect "ARM static binary runs in QEMU without -L" "Hello" "$out"
}

# ===========================================================================
proof_t2() {
    set_board "$1"
    header "T2 proof: my crosstool-NG toolchain $TUPLE"
    local gcc="$TOOLCHAIN_BIN/$TUPLE-gcc" gxx="$TOOLCHAIN_BIN/$TUPLE-g++"

    step "Toolchain installed"
    check "$TUPLE-gcc in $XTOOLS" test -x "$gcc"
    [[ -x "$gcc" ]] || { fail "build it with ./t2/t2-toolchain.sh $BOARD"; return; }
    check "$TUPLE-g++ (C++ enabled)" test -x "$gxx"
    check "$TUPLE-gdb (cross debugger)" test -x "$TOOLCHAIN_BIN/$TUPLE-gdb"
    check "defconfig saved in repo (t2/$BOARD-defconfig)" test -f "$REPO/t2/$BOARD-defconfig"

    step "How it was built"
    local ver conf sysroot
    ver="$("$gcc" --version | head -1)"; show version "$ver"
    expect "built by crosstool-NG 1.29.0" "crosstool-NG 1.29.0" "$ver"
    conf="$("$gcc" -v 2>&1 | grep '^Configured with')"
    if [[ $BOARD == bbb ]]; then
        expect "CPU = Cortex-A8" "with-cpu=cortex-a8" "$conf"
        expect "hard-float ABI" "with-float=hard" "$conf"
    else
        expect "CPU = Cortex-A72" "cortex-a72" "$conf"
    fi
    expect "C and C++ languages" "enable-languages=[^ ]*c\+\+" "$conf"
    sysroot="$("$gcc" -print-sysroot)"; show sysroot "$sysroot"
    local libc hdr code
    libc="$(ls "$sysroot"/lib/libc.so.* "$sysroot"/lib64/libc.so.* 2>/dev/null | head -1)"
    show "C library" "${libc:-not found}"
    check "glibc in sysroot" test -n "$libc"
    hdr="$sysroot/usr/include/linux/version.h"
    if [[ -f "$hdr" ]]; then
        code="$(awk '/LINUX_VERSION_CODE/ { print $3 }' "$hdr")"
        show "kernel headers" "$((code >> 16)).$(((code >> 8) & 255)).$((code & 255))"
        expect "kernel headers are 6.6" "^6\.6\." "$((code >> 16)).$(((code >> 8) & 255))."
    else
        fail "linux/version.h not found in sysroot"
    fi

    step "Compile and run C and C++"
    printf '#include <stdio.h>\nint main(void){puts("Hello from my own toolchain");return 0;}\n' > "$TMP/h.c"
    printf '#include <iostream>\n#include <vector>\nint main(){std::vector<int> v{1,2,3};std::cout<<"C++ OK, size="<<v.size()<<std::endl;}\n' > "$TMP/h.cpp"
    check "C program compiles"   "$gcc" -O2 -o "$TMP/hc" "$TMP/h.c"
    check "C++ program compiles" "$gxx" -O2 -o "$TMP/hcpp" "$TMP/h.cpp"
    local f out
    f="$(file -b "$TMP/hc" 2>&1)"; show file "$f"
    [[ $BOARD == bbb ]] && expect "output is 32-bit ARM" "ARM, EABI5" "$f" \
                        || expect "output is AArch64" "ARM aarch64" "$f"
    out="$("$QEMU_USER" -L "$sysroot" "$TMP/hc" 2>&1)";   show "C run" "$out"
    expect "C program runs in QEMU" "Hello from my own toolchain" "$out"
    out="$("$QEMU_USER" -L "$sysroot" "$TMP/hcpp" 2>&1)"; show "C++ run" "$out"
    expect "C++ program runs in QEMU (libstdc++ works)" "C\+\+ OK, size=3" "$out"
}

# ===========================================================================
proof_t3() {
    local target="$1" ksrc table image qemu_sys
    local t3="$REPO/t3"
    case "$target" in
        x86)  ksrc="$t3/linux-6.6";      table=arch/x86/entry/syscalls/syscall_64.tbl
              image=arch/x86/boot/bzImage; qemu_sys=qemu-system-x86_64 ;;
        bbb)  ksrc="$t3/linux-6.6-bbb";  table=arch/arm/tools/syscall.tbl
              image=arch/arm/boot/zImage;  qemu_sys=qemu-system-arm ;;
        rpi4) ksrc="$t3/linux-6.6-rpi4"; table=include/uapi/asm-generic/unistd.h
              image=arch/arm64/boot/Image; qemu_sys=qemu-system-aarch64 ;;
        *)    fail "T3 target must be x86, bbb or rpi4"; return ;;
    esac
    header "T3 proof: helloworld system call, target $target"

    step "Objective 1: helloworld/ folder and its files"
    check "kernel tree ${ksrc#"$REPO"/} exists" test -d "$ksrc"
    [[ -d "$ksrc" ]] || { fail "run ./t3/t3-syscall.sh $target first"; return; }
    check "helloworld/helloworld.c exists" test -f "$ksrc/helloworld/helloworld.c"
    check "helloworld/Makefile exists" test -f "$ksrc/helloworld/Makefile"
    expect "SYSCALL_DEFINE0(helloworld) in helloworld.c" "SYSCALL_DEFINE0\(helloworld\)" \
        "$(cat "$ksrc/helloworld/helloworld.c" 2>/dev/null)"

    step "Objective 2: syscall added in the right kernel files"
    expect "Kbuild descends into helloworld/" "helloworld/" "$(cat "$ksrc/Kbuild" 2>/dev/null)"
    expect "prototype in include/linux/syscalls.h" "sys_helloworld" \
        "$(cat "$ksrc/include/linux/syscalls.h" 2>/dev/null)"
    local line
    line="$(grep -n helloworld "$ksrc/$table" 2>/dev/null | head -2)"
    show "$table" "${line:-not found}"
    expect "number registered in $table" "helloworld" "$line"
    echo "        git diff --stat:"
    (cd "$ksrc" && git add -N helloworld 2>/dev/null; git diff --stat | sed 's/^/          /')
    check "patch saved in t3/" compgen -G "$t3/000*-helloworld-syscall-*.patch"

    step "Objective 3: kernel compiled"
    check "$image exists" test -f "$ksrc/$image"
    show "kernel version" "$(make -s -C "$ksrc" kernelversion 2>/dev/null)"
    [[ -f "$ksrc/$image" ]] && show "image" "$(file -b "$ksrc/$image" | cut -c1-90)"
    line="$(grep -i 'sys_helloworld' "$ksrc/System.map" 2>/dev/null | head -3 | tr '\n' ' ')"
    show "System.map" "${line:-not found}"
    expect "sys_helloworld is linked into the kernel" "sys_helloworld" "$line"

    step "Objective 4: boot in QEMU, syscall prints Hello World"
    local initrd="$t3/initramfs-$target.cpio"
    check "initramfs-$target.cpio exists" test -f "$initrd"
    command -v "$qemu_sys" >/dev/null || { fail "$qemu_sys not installed"; return; }
    [[ -f "$initrd" && -f "$ksrc/$image" ]] || return
    local args=(-nographic -no-reboot -initrd "$initrd" -kernel "$ksrc/$image")
    case "$target" in
        x86)  [[ -w /dev/kvm ]] && args+=(-enable-kvm -cpu host)
              args+=(-m 512M -append "console=ttyS0 rdinit=/init") ;;
        bbb)  args+=(-M vexpress-a9 -m 256M -dtb "$ksrc/arch/arm/boot/dts/arm/vexpress-v2p-ca9.dtb"
                     -append "console=ttyAMA0 rdinit=/init") ;;
        rpi4) args+=(-M virt -cpu cortex-a72 -m 512M -append "console=ttyAMA0 rdinit=/init") ;;
    esac
    local out
    # timeout: if the VM hangs, the proof fails instead of blocking forever
    out="$(timeout 180 "$qemu_sys" "${args[@]}" </dev/null 2>&1)"
    echo "        console (relevant lines):"
    grep -E "Linux version|Run /init|Hello World|returned|Power down|panic" <<<"$out" | sed 's/^/          /'
    expect "booted my kernel" "Linux version" "$out"
    expect "kernel printed Hello World (printk)" "Hello World" "$out"
    expect "syscall returned 0 to user space" "returned 0" "$out"
}

# ===========================================================================
proof_t4() {
    set_board "$1"
    local br_src="${BR_SRC:-$HOME/buildroot-labs/buildroot}"
    local out="${BR_OUT:-$br_src/output-$BOARD}"
    local img="$out/images"
    header "T4 proof: Buildroot image for $BOARD (${out})"

    step "Configuration"
    check "Buildroot output exists" test -f "$out/.config"
    [[ -f "$out/.config" ]] || { fail "run ./t4/t4-buildroot.sh $BOARD (or set BR_OUT)"; return; }
    check "defconfig saved in repo (t4/configs/${BOARD}_defconfig)" test -f "$REPO/t4/configs/${BOARD}_defconfig"
    show "Buildroot" "$(git -C "$br_src" describe --tags 2>/dev/null || echo unknown)"
    grep -E '^BR2_(cortex_a8|cortex_a72|ARM_EABIHF|TOOLCHAIN_EXTERNAL_PATH|LINUX_KERNEL_CUSTOM_VERSION_VALUE|LINUX_KERNEL_INTREE_DTS_NAME|TARGET_UBOOT_BOARD_DEFCONFIG|JLEVEL)=' \
        "$out/.config" | sed 's/^/        /'
    if [[ $BOARD == bbb ]]; then
        expect "target CPU Cortex-A8" "BR2_cortex_a8=y" "$(cat "$out/.config")"
    else
        expect "target CPU Cortex-A72" "BR2_cortex_a72=y" "$(cat "$out/.config")"
    fi

    step "Images produced"
    ls -lh "$img" 2>/dev/null | sed 's/^/        /'
    if [[ $BOARD == bbb ]]; then
        check "MLO (U-Boot SPL)" test -f "$img/MLO"
        check "u-boot.img" test -f "$img/u-boot.img"
        check "zImage (kernel)" test -f "$img/zImage"
        check "am335x-boneblack*.dtb" compgen -G "$img/am335x-boneblack*.dtb"
    else
        check "Image (arm64 kernel)" test -f "$img/Image"
        check "bcm2711-rpi-4-b.dtb" compgen -G "$img/bcm2711-rpi-4-b.dtb"
    fi
    check "root filesystem (rootfs.tar, rootfs.ext4 or sdcard.img)" \
        compgen -G "$img/rootfs.tar" -G "$img/rootfs.ext[24]" -G "$img/sdcard.img"

    step "Root filesystem is for the board's CPU"
    local bb
    bb="$(file -bL "$out/target/bin/busybox" 2>/dev/null)"; show busybox "${bb:-not found}"
    [[ $BOARD == bbb ]] && expect "BusyBox is 32-bit ARM" "ARM, EABI5" "$bb" \
                        || expect "BusyBox is AArch64" "ARM aarch64" "$bb"
    show "rootfs size" "$(du -sh "$out/target" 2>/dev/null | cut -f1)"

    step "Boot on the real board (serial log)"
    local boot_log="$REPO/t4/boot-$BOARD.log"
    if [[ -f "$boot_log" ]]; then
        local log; log="$(tr -d '\r' < "$boot_log")"
        grep -E "U-Boot SPL|U-Boot 20|Linux version|Run /sbin/init|Welcome to|login:" <<<"$log" | sed 's/^/        /'
        expect "U-Boot started" "U-Boot" "$log"
        expect "kernel started" "Linux version" "$log"
        expect "reached a login prompt" "login:" "$log"
    else
        fail "no t4/boot-$BOARD.log yet. Record one while booting the board:
              picocom -b 115200 --logfile t4/boot-$BOARD.log /dev/ttyUSB0"
    fi
}

# ===========================================================================
run_one() {   # task target
    local task="$1" target="$2" stamp
    stamp="$(date +%Y%m%d-%H%M)"
    mkdir -p "$LOG_DIR"
    local log="$LOG_DIR/$task-$target-$stamp.txt"
    PASS=0; FAIL=0
    {
        "proof_$task" "$target"
        echo
        echo "RESULT $task $target: $PASS passed, $FAIL failed"
    } 2>&1 | sed -u 's/\x1b\[[0-9;]*m//g' | tee "$log"
    echo "Saved: ${log#"$REPO"/}"
    # PASS/FAIL live in the subshell of the pipe, so read the result from the log
    grep -q ", 0 failed$" "$log"
}

TASK="${1:-}"
TARGET="${2:-}"
STATUS=0

case "$TASK" in
    t1|t2|t4)
        case "$TARGET" in
            bbb|rpi4) run_one "$TASK" "$TARGET" || STATUS=1 ;;
            both)     run_one "$TASK" bbb || STATUS=1; run_one "$TASK" rpi4 || STATUS=1 ;;
            *)        die "usage: $0 $TASK <bbb|rpi4|both>" ;;
        esac ;;
    t3)
        case "$TARGET" in
            x86|bbb|rpi4) run_one t3 "$TARGET" || STATUS=1 ;;
            *)            die "usage: $0 t3 <x86|bbb|rpi4>" ;;
        esac ;;
    all)
        for t in t1 t2 t4; do
            run_one "$t" bbb || STATUS=1
            run_one "$t" rpi4 || STATUS=1
        done
        run_one t3 x86 || STATUS=1 ;;
    *)
        die "usage: $0 <t1|t2|t3|t4> <board>   or   $0 all" ;;
esac

if ((STATUS == 0)); then ok "all proofs passed"; else warn "some checks failed, see the logs in proof/logs/"; fi
exit "$STATUS"
