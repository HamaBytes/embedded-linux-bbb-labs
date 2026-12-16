#!/usr/bin/env bash
# T2: build my own cross toolchain with crosstool-NG 1.29.0, then test it.
#
# Usage:   ./t2/t2-toolchain.sh <bbb|rpi4>
#          FORCE=1 ./t2/t2-toolchain.sh bbb     # rebuild even if it already exists
#
# Input:   t2/<board>-defconfig   (made once with `ct-ng menuconfig` + `ct-ng savedefconfig`)
# Output:  ~/x-tools/<tuple>/     arm-cortex_a8-linux-gnueabihf (bbb) or aarch64-rpi4-linux-gnu (rpi4)
#
# Time with 4 jobs on my PC: BBB 125 min, Pi 4 66 min. Never run it next to another big build.
# Safe to run again: an existing toolchain is only tested, not rebuilt.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

set_board "${1:-}"
need_cmds git gcc g++ "$QEMU_USER" file

CTNG_VERSION=1.29.0
CTNG_SRC="$REPO/t2/crosstool-ng"          # git clone, ignored by .gitignore
CTNG_PREFIX="$REPO/t2/ct-ng-1.29"         # installed ct-ng, ignored by .gitignore
CTNG="$CTNG_PREFIX/bin/ct-ng"             # full path: my ~/.zshrc has an old ct-ng alias
DEFCONFIG="$REPO/t2/$BOARD-defconfig"
BUILD_DIR="$WORK/t2-$BOARD"               # .build/ grows to several GB, keep it out of the repo

# ---------------------------------------------------------------------------
step "1. crosstool-NG $CTNG_VERSION"
# ---------------------------------------------------------------------------
if [[ -x "$CTNG" ]] && "$CTNG" version 2>/dev/null | grep -q "$CTNG_VERSION"; then
    ok "already installed in ${CTNG_PREFIX#"$REPO"/}"
else
    if [[ ! -d "$CTNG_SRC/.git" ]]; then
        run git clone https://github.com/crosstool-ng/crosstool-ng.git "$CTNG_SRC"
    fi
    (
        cd "$CTNG_SRC"
        run git checkout "crosstool-ng-$CTNG_VERSION"
        run ./bootstrap
        run ./configure --prefix="$CTNG_PREFIX"
        run make -j"$JOBS"
        run make install
    )
    ok "installed ct-ng $CTNG_VERSION"
fi

# ---------------------------------------------------------------------------
step "2. Build the $TUPLE toolchain"
# ---------------------------------------------------------------------------
if [[ -x "$TOOLCHAIN_BIN/$TUPLE-gcc" && "${FORCE:-0}" != 1 ]]; then
    ok "already built in $XTOOLS/$TUPLE (FORCE=1 to rebuild)"
else
    [[ -f "$DEFCONFIG" ]] || die "missing ${DEFCONFIG#"$REPO"/}. Make it once:
    mkdir -p $BUILD_DIR && cd $BUILD_DIR
    $CTNG list-samples              # pick the closest sample, then:
    $CTNG menuconfig                # CPU, float, glibc, headers 6.6, C++ on, not read-only
    $CTNG savedefconfig && cp defconfig $DEFCONFIG"

    check_memory
    mkdir -p "$BUILD_DIR"
    cd "$BUILD_DIR"
    run cp "$DEFCONFIG" defconfig
    run "$CTNG" defconfig            # defconfig (short) -> .config (every option)
    # ct-ng refuses to run with LD_LIBRARY_PATH set
    unset LD_LIBRARY_PATH
    # build.N = N parallel jobs. The GCC step is the one that ran out of memory with 17.
    printf '  $ %s build.%s 2>&1 | tee build.log\n' "$CTNG" "$JOBS"
    "$CTNG" "build.$JOBS" 2>&1 | tee build.log
    ok "toolchain installed in $XTOOLS/$TUPLE"
fi

# ---------------------------------------------------------------------------
step "3. Test it: C and C++, run with QEMU"
# ---------------------------------------------------------------------------
need_toolchain
TEST_DIR="$REPO/t2/test"
OUT="$TEST_DIR/build-$BOARD"
mkdir -p "$OUT"

if [[ ! -f "$TEST_DIR/hello.c" ]]; then
    printf '#include <stdio.h>\nint main(void) { puts("Hello from my own toolchain"); return 0; }\n' \
        > "$TEST_DIR/hello.c"
fi
if [[ ! -f "$TEST_DIR/hello.cpp" ]]; then
    cat > "$TEST_DIR/hello.cpp" <<'EOF'
#include <iostream>
#include <string>
#include <vector>

int main()
{
    std::vector<std::string> parts{"C++", "is", "OK"};
    std::cout << parts[0] << " " << parts[2] << ", size=" << parts.size() << std::endl;
    return 0;
}
EOF
fi

run "$TUPLE-gcc" --version
run "$TUPLE-gcc" -Wall -O2 -o "$OUT/hello-$BOARD"     "$TEST_DIR/hello.c"
run "$TUPLE-g++" -Wall -O2 -o "$OUT/hello-$BOARD-cpp" "$TEST_DIR/hello.cpp"
file "$OUT/hello-$BOARD" "$OUT/hello-$BOARD-cpp"

# The ARM glibc, loader and libstdc++ are in the toolchain's sysroot.
SYSROOT="$("$TUPLE-gcc" -print-sysroot)"
run "$QEMU_USER" -L "$SYSROOT" "$OUT/hello-$BOARD"
run "$QEMU_USER" -L "$SYSROOT" "$OUT/hello-$BOARD-cpp"

ok "T2 done for $BOARD: $TUPLE works for C and C++"
