#!/usr/bin/env bash
# T4: build a minimal Linux image (U-Boot + kernel + root filesystem) with Buildroot.
#
# Usage:   ./t4/t4-buildroot.sh <bbb|rpi4>
#          ./t4/t4-buildroot.sh bbb menuconfig      # change the config, then saves it back to t4/configs/
#
# Inputs:
#   t4/configs/<board>_defconfig   my saved config (from `make savedefconfig`)
#                                  if missing: Buildroot's own beaglebone_defconfig / raspberrypi4_64_defconfig
#   t4/external/                   optional BR2_EXTERNAL tree (my packages, board files, patches)
#
# Layout:
#   t4/buildroot/                      Buildroot, pinned commit (ignored by the repo)
#   t4/buildroot/output/images/        BBB result   (in-tree build, as in my first build)
#   t4/buildroot/output-rpi4/images/   Pi 4 result  (out-of-tree build, O=)
#   t4/configs/<board>_defconfig       saved config (committed)
#
# Writing the SD card is NOT done here on purpose: a wrong /dev name wipes a disk.
# Safe to run again: Buildroot only rebuilds what changed.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/scripts/common.sh"

set_board "${1:-}"
ACTION="${2:-build}"
need_cmds git make gcc g++ patch perl rsync wget cpio unzip bc file

# The exact Buildroot commit I built with (master, 7 Dec 2026). Same commit = same package versions.
BR_REF="${BR_REF:-8356a8176db13e65dc528ae6f448e4ab2a643996}"
BR_SRC="${BR_SRC:-$REPO/t4/buildroot}"
if [[ $BOARD == bbb ]]; then
    BR_OUT="$BR_SRC/output"          # in-tree: .config is $BR_SRC/.config
    CONFIG_FILE="$BR_SRC/.config"
else
    BR_OUT="$BR_SRC/output-$BOARD"   # out-of-tree: .config is in the output folder
    CONFIG_FILE="$BR_OUT/.config"
fi
MY_DEFCONFIG="$REPO/t4/configs/${BOARD}_defconfig"
EXTERNAL="$REPO/t4/external"

case "$BOARD" in
    bbb)  UPSTREAM_DEFCONFIG=beaglebone_defconfig ;;
    rpi4) UPSTREAM_DEFCONFIG=raspberrypi4_64_defconfig ;;
esac

# ---------------------------------------------------------------------------
step "1. Buildroot (commit ${BR_REF:0:8}) in ${BR_SRC#"$REPO"/}"
# ---------------------------------------------------------------------------
if [[ -d "$BR_SRC/.git" ]]; then
    ok "already cloned, at $(git -C "$BR_SRC" log -1 --format='%h %cd' --date=short)"
else
    mkdir -p "$(dirname "$BR_SRC")"
    run git clone https://gitlab.com/buildroot.org/buildroot.git "$BR_SRC"
    # A fixed commit pins every package version: same input, same image.
    run git -C "$BR_SRC" checkout -b hama "$BR_REF"
fi

# Every make call goes through this: output folder per board, optional external tree.
BR_MAKE=(make -C "$BR_SRC")
[[ $BR_OUT != "$BR_SRC/output" ]] && BR_MAKE+=(O="$BR_OUT")
if [[ -f "$EXTERNAL/external.desc" ]]; then
    BR_MAKE+=(BR2_EXTERNAL="$EXTERNAL")
    ok "using BR2_EXTERNAL tree t4/external"
fi

# ---------------------------------------------------------------------------
step "2. Configuration"
# ---------------------------------------------------------------------------
if [[ -f "$CONFIG_FILE" ]]; then
    ok "existing config ${CONFIG_FILE#"$REPO"/}"
elif [[ -f "$MY_DEFCONFIG" ]]; then
    run "${BR_MAKE[@]}" BR2_DEFCONFIG="$MY_DEFCONFIG" defconfig
else
    warn "no t4/configs/${BOARD}_defconfig yet, starting from Buildroot's $UPSTREAM_DEFCONFIG"
    run "${BR_MAKE[@]}" "$UPSTREAM_DEFCONFIG"
fi

# Cap the parallel jobs inside each package build (Buildroot's own setting, not make -j).
sed -i "s/^BR2_JLEVEL=.*/BR2_JLEVEL=$JOBS/" "$CONFIG_FILE"
"${BR_MAKE[@]}" -s olddefconfig >/dev/null
grep -E '^BR2_(JLEVEL|cortex_a8|cortex_a72|TOOLCHAIN_EXTERNAL_PATH|LINUX_KERNEL_CUSTOM_VERSION_VALUE|TARGET_UBOOT_BOARD_DEFCONFIG)=' \
    "$CONFIG_FILE" | sed 's/^/  /' || true

[[ "$ACTION" == menuconfig ]] && run "${BR_MAKE[@]}" menuconfig
# Keep a short copy of the config in the repo: that is what makes the image reproducible.
mkdir -p "$REPO/t4/configs"
"${BR_MAKE[@]}" -s BR2_DEFCONFIG="$MY_DEFCONFIG" savedefconfig >/dev/null
ok "config saved to t4/configs/${BOARD}_defconfig (commit it)"

# ---------------------------------------------------------------------------
step "3. Build (first time: 30 to 90 min)"
# ---------------------------------------------------------------------------
check_memory
LOG="$BR_OUT/build.log"
mkdir -p "$BR_OUT"
printf '  $ %s 2>&1 | tee %s\n' "${BR_MAKE[*]}" "$LOG"
"${BR_MAKE[@]}" 2>&1 | tee "$LOG"

# ---------------------------------------------------------------------------
step "4. Result"
# ---------------------------------------------------------------------------
IMAGES="$BR_OUT/images"
ls -lh "$IMAGES" | sed 's/^/  /'
echo
echo "  Root filesystem size on target:"
du -sh "$BR_OUT/target" | sed 's/^/  /'

if [[ -f "$IMAGES/sdcard.img" ]]; then
    cat <<EOF

  To write the SD card (check the name with lsblk BEFORE and AFTER inserting the card):
    lsblk
    sudo dd if=$IMAGES/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
EOF
else
    cat <<EOF

  No sdcard.img (my Lab 1 config makes rootfs.tar). Copy by hand, as in Lab 1:
    boot partition (FAT32): MLO u-boot.img zImage *.dtb extlinux/extlinux.conf
    rootfs partition (ext4): sudo tar -C /media/\$USER/rootfs -xf $IMAGES/rootfs.tar
EOF
fi

ok "T4 done for $BOARD"
