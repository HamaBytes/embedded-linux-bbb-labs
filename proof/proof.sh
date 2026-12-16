#!/usr/bin/env bash
# proof/proof.sh: prove that each task works, without rebuilding anything big.
#
# Usage:   ./proof/proof.sh t1 bbb        # one task, one board
#          ./proof/proof.sh t3 arm        # T3 targets: arm (= bbb) | x86
#          ./proof/proof.sh t2 both       # both boards
#          ./proof/proof.sh all           # T1, T2, T4 on both boards + T3 arm and x86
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
    check "defconfig saved in repo (t2/$BOARD/defconfig)" test -f "$REPO/t2/$BOARD/defconfig"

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
    local target="$1"
    [[ $target == bbb ]] && target=arm
    local t3="$REPO/t3" ksrc="$REPO/t3/linux-6.6" build image qemu_sys
    case "$target" in
        arm) build="$t3/build/qemu-arm"; image=arch/arm/boot/zImage;  qemu_sys=qemu-system-arm ;;
        x86) build="$t3/build/x86_64";   image=arch/x86/boot/bzImage; qemu_sys=qemu-system-x86_64 ;;
        *)   fail "T3 target must be arm (bbb) or x86"; return ;;
    esac
    header "T3 proof: lab_hello system call, target $target"

    step "1. Source change: the syscall is in the kernel files"
    check "kernel tree t3/linux-6.6 exists" test -d "$ksrc"
    [[ -d "$ksrc" ]] || { fail "run ./t3/t3-syscall.sh $target first"; return; }
    show "kernel version" "$(make -s -C "$ksrc" kernelversion 2>/dev/null)"
    local line
    line="$(grep -n lab_hello "$ksrc/arch/arm/tools/syscall.tbl" 2>/dev/null)"
    show "arch/arm/tools/syscall.tbl" "${line:-not found}"
    expect "number 453 registered for ARM" "453[[:space:]]+common[[:space:]]+lab_hello" "$line"
    line="$(grep -n 'sys_lab_hello' "$ksrc/include/linux/syscalls.h" 2>/dev/null)"
    show "include/linux/syscalls.h" "${line:-not found}"
    expect "prototype declared" "sys_lab_hello\(int x\)" "$line"
    line="$(grep -n -A4 'SYSCALL_DEFINE1(lab_hello' "$ksrc/kernel/sys.c" 2>/dev/null)"
    echo "        kernel/sys.c:"; sed 's/^/          /' <<<"$line"
    expect "SYSCALL_DEFINE1(lab_hello, int, x) in kernel/sys.c" "SYSCALL_DEFINE1\(lab_hello" "$line"
    expect "returns 2 * x" "return 2L? ?\* ?x" "$line"
    check "patch saved in repo (t3/patches/)" compgen -G "$t3/patches/*.patch"

    step "2. Kernel compiled"
    check "${image} built in ${build#"$REPO"/}" test -f "$build/$image"
    [[ -f "$build/$image" ]] && show image "$(file -b "$build/$image" | cut -c1-90)"
    line="$(grep 'sys_lab_hello' "$build/System.map" 2>/dev/null | head -2 | tr '\n' ' ')"
    show "System.map" "${line:-not found}"
    expect "sys_lab_hello linked into the kernel" "sys_lab_hello" "$line"

    step "3. Boot in QEMU and call it"
    command -v "$qemu_sys" >/dev/null || { fail "$qemu_sys not installed"; return; }
    [[ -f "$build/$image" ]] || return
    local out initrd
    if [[ $target == arm ]]; then
        initrd="$t3/build/initramfs-arm.cpio"
        check "initramfs-arm.cpio exists (made by t3-syscall.sh arm)" test -f "$initrd"
        [[ -f "$initrd" ]] || return
        out="$(timeout 180 "$qemu_sys" -M vexpress-a9 -m 256M -nographic -no-reboot \
            -kernel "$build/$image" -dtb "$build/arch/arm/boot/dts/arm/vexpress-v2p-ca9.dtb" \
            -initrd "$initrd" -append "console=ttyAMA0 rdinit=/init panic=-1" </dev/null 2>&1)"
        echo "        console (relevant lines):"
        grep -E "Linux version|Run /init|lab_hello|Calling|Returned|SUCCESS|FAILURE|failed|panic|powering" <<<"$out" | sed 's/^/          /'
        expect "my kernel booted" "Linux version 6\.6" "$out"
        expect "kernel log: lab_hello called with x=21" "lab_hello: called by PID [0-9]+ with x=21" "$out"
        expect "user space got 42 back" "Returned value: 42" "$out"
        expect "test program says SUCCESS" "SUCCESS: lab_hello works" "$out"
    else
        initrd="$t3/build/rootfs.cpio.gz"
        check "rootfs.cpio.gz exists" test -f "$initrd"
        [[ -f "$initrd" ]] || return
        local kvm=(); [[ -w /dev/kvm ]] && kvm=(-enable-kvm -cpu host)
        # stdin is empty, so the BusyBox shell exits, init dies, panic=-1 reboots, -no-reboot stops QEMU
        out="$(timeout 120 "$qemu_sys" "${kvm[@]}" -m 512M -nographic -no-reboot \
            -kernel "$build/$image" -initrd "$initrd" -append "console=ttyS0 panic=-1" </dev/null 2>&1)"
        echo "        console (relevant lines):"
        grep -E "Linux version|Run /init|Welcome|Mounting|successfully" <<<"$out" | sed 's/^/          /'
        expect "my kernel booted" "Linux version 6\.6" "$out"
        expect "init script ran" "Kernel successfully booted" "$out"
    fi
}

# ===========================================================================
proof_t4() {
    set_board "$1"
    local br_src="${BR_SRC:-$REPO/t4/buildroot}" out cfg
    if [[ $BOARD == bbb ]]; then out="$br_src/output"; cfg="$br_src/.config"
    else out="$br_src/output-$BOARD"; cfg="$out/.config"; fi
    local img="$out/images"
    header "T4 proof: Buildroot image for $BOARD (${out#"$REPO"/})"

    step "Configuration"
    check "Buildroot config exists" test -f "$cfg"
    [[ -f "$cfg" ]] || { fail "run ./t4/t4-buildroot.sh $BOARD"; return; }
    check "defconfig saved in repo (t4/configs/${BOARD}_defconfig)" test -f "$REPO/t4/configs/${BOARD}_defconfig"
    show "Buildroot commit" "$(git -C "$br_src" log -1 --format='%h %cd' --date=short 2>/dev/null)"
    grep -E '^BR2_(cortex_a8|cortex_a72|ARM_EABIHF|TOOLCHAIN_EXTERNAL_BOOTLIN|TOOLCHAIN_EXTERNAL_PATH|LINUX_KERNEL_CUSTOM_VERSION_VALUE|LINUX_KERNEL_DEFCONFIG|TARGET_UBOOT_BOARD_DEFCONFIG|JLEVEL)=' \
        "$cfg" | sed 's/^/        /'
    if [[ $BOARD == bbb ]]; then
        expect "target CPU Cortex-A8" "BR2_cortex_a8=y" "$(cat "$cfg")"
    else
        expect "target CPU Cortex-A72" "BR2_cortex_a72=y" "$(cat "$cfg")"
    fi

    step "Images produced"
    ls -lh "$img" 2>/dev/null | sed 's/^/        /'
    if [[ $BOARD == bbb ]]; then
        check "MLO (U-Boot SPL, loaded by the AM335x ROM)" test -f "$img/MLO"
        check "u-boot.img" test -f "$img/u-boot.img"
        check "zImage (kernel)" test -f "$img/zImage"
        check "am335x-boneblack.dtb" test -f "$img/am335x-boneblack.dtb"
        check "extlinux/extlinux.conf (U-Boot boot menu)" test -f "$img/extlinux/extlinux.conf"
    else
        check "Image (arm64 kernel)" test -f "$img/Image"
        check "bcm2711-rpi-4-b.dtb" test -f "$img/bcm2711-rpi-4-b.dtb"
    fi
    check "sdcard.img (ready to write with dd)" test -f "$img/sdcard.img"
    if [[ -f "$img/sdcard.img" ]] && command -v fdisk >/dev/null; then
        echo "        partitions in sdcard.img:"
        fdisk -l "$img/sdcard.img" 2>/dev/null | grep -E "^$img|Device" | sed 's/^/          /'
    fi

    step "Root filesystem is for the board's CPU"
    local bb
    bb="$(file -bL "$out/target/bin/busybox" 2>/dev/null)"; show busybox "${bb:-not found}"
    if [[ $BOARD == bbb ]]; then expect "BusyBox is 32-bit ARM" "ARM, EABI5" "$bb"
    else expect "BusyBox is AArch64" "ARM aarch64" "$bb"; fi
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
            arm|bbb|x86) run_one t3 "$TARGET" || STATUS=1 ;;
            *)           die "usage: $0 t3 <arm|x86>" ;;
        esac ;;
    all)
        for t in t1 t2 t4; do
            run_one "$t" bbb || STATUS=1
            run_one "$t" rpi4 || STATUS=1
        done
        run_one t3 arm || STATUS=1
        run_one t3 x86 || STATUS=1 ;;
    *)
        die "usage: $0 <t1|t2|t3|t4> <board>   or   $0 all" ;;
esac

if ((STATUS == 0)); then ok "all proofs passed"; else warn "some checks failed, see the logs in proof/logs/"; fi
exit "$STATUS"
