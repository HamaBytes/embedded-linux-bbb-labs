# Embedded Linux on BeagleBone Black and Raspberry Pi 4

From a bare cross-compiler to a bootable Linux image, built step by step: cross-compiling and QEMU, my own crosstool-NG toolchains, a new Linux system call, and a Buildroot image. Every task has **one script** that redoes it from scratch, for the **BeagleBone Black** and the **Raspberry Pi 4**.

This repository holds my **sources, configs, patches, scripts and notes**. The big source trees, toolchains and build outputs are not committed (see `.gitignore`): the scripts download and rebuild them.

## The two boards

| | BeagleBone Black (`bbb`) | Raspberry Pi 4 (`rpi4`) |
| --- | --- | --- |
| SoC | TI AM335x | Broadcom BCM2711 |
| CPU | Cortex-A8, ARMv7, **32-bit** | Cortex-A72, ARMv8, **64-bit** |
| Float | hard-float, VFPv3 (`gnueabihf`) | built in (AArch64) |
| Kernel `ARCH` | `arm` | `arm64` |
| My toolchain (T2) | `arm-cortex_a8-linux-gnueabihf` | `aarch64-rpi4-linux-gnu` |
| QEMU user mode | `qemu-arm` | `qemu-aarch64` |
| QEMU system (no exact board model) | `qemu-system-arm -M vexpress-a9` | `qemu-system-aarch64 -M virt -cpu cortex-a72` |
| Buildroot start config | `beaglebone_defconfig` | `raspberrypi4_64_defconfig` |
| First boot stage | ROM loads `MLO` (U-Boot SPL) → `u-boot.img` | EEPROM loads `start4.elf` → `config.txt` → kernel or `u-boot.bin` |

## Status

| Task | What | BBB | Pi 4 |
| --- | --- | --- | --- |
| T1 | Cross-compile C for ARM, run it with QEMU | ✅ | ✅ |
| T2 | Build my own cross toolchains with crosstool-NG 1.29.0 | ✅ | ✅ |
| T3 | Add a system call to Linux 6.6 (graded on x86_64 in QEMU, ARM as bonus) | TODO | TODO |
| T4 | Minimal Linux image with Buildroot 2025.02.6 | TODO | TODO |

## Repository layout

```
scripts/common.sh          shared helpers: board settings, job limit, checks
t1/t1-cross-qemu.sh        T1 script        t1/hello.c
t2/t2-toolchain.sh         T2 script        t2/bbb-defconfig, t2/rpi4-defconfig, t2/test/
t3/t3-syscall.sh           T3 script        t3/*.patch, t3/program.c, t3/qemu-*.log
t4/t4-buildroot.sh         T4 script        t4/configs/<board>_defconfig, t4/external/ (optional), t4/boot-<board>.log
proof/proof.sh             checks every task, PASS/FAIL, evidence in proof/logs/
```

## Quick start

```sh
git clone https://github.com/HamaBytes/embedded-linux-bbb-labs.git
cd embedded-linux-bbb-labs

./t1/t1-cross-qemu.sh bbb      # or rpi4
./t2/t2-toolchain.sh  bbb      # or rpi4   (1 to 2 hours the first time)
./t3/t3-syscall.sh    x86      # graded version; bbb / rpi4 = ARM bonus
./t4/t4-buildroot.sh  bbb      # or rpi4   (30 to 90 min the first time)
```

Every script:
- stops at the first error (`set -euo pipefail`) and says what is missing;
- can be run again: finished steps are detected and skipped (clone, toolchain, patch, config);
- prints each important command before running it, so the output doubles as a demo;
- uses **4 parallel jobs** by default. Change it with `JOBS=2 ./t4/t4-buildroot.sh bbb`.

## Proof that it works

`./proof/proof.sh` checks the results of each task without rebuilding anything big, prints `PASS` / `FAIL` for every check, and saves the output in `proof/logs/<task>-<target>-<date>.txt`. Those logs are committed as evidence.

```sh
./proof/proof.sh t1 both     # cross-compilers, file formats, QEMU runs
./proof/proof.sh t2 both     # ct-ng 1.29.0, CPU/float/glibc/headers 6.6, C and C++ run in QEMU
./proof/proof.sh t3 x86      # the teacher's 4 objectives, then a fresh boot in QEMU
./proof/proof.sh t4 bbb      # config, MLO/u-boot.img/zImage/dtb, ARM BusyBox, serial boot log
./proof/proof.sh all         # everything above
```

For T4 on the real board, record the serial console while it boots, and the proof script reads it:
```sh
picocom -b 115200 --logfile t4/boot-bbb.log /dev/ttyUSB0
```

Big trees go outside the repo or into ignored folders: `~/x-tools/` (toolchains), `~/el-work/` (crosstool-NG build dirs), `~/buildroot-labs/buildroot/` (Buildroot).

## Host setup (Ubuntu / Pop!_OS)

```sh
sudo apt install build-essential git file bc flex bison cpio rsync wget unzip patch perl \
  libncurses-dev libssl-dev libelf-dev dwarves \
  gcc-arm-linux-gnueabihf gcc-aarch64-linux-gnu \
  qemu-user qemu-system-arm qemu-system-x86 \
  autoconf automake libtool libtool-bin gperf texinfo help2man gawk python3-dev
```
The last line is what crosstool-NG needs to build itself.

**Two traps on my PC:**
- STM32CubeCLT puts its own `make` before `/usr/bin` in `PATH`. The scripts put `/usr/bin` first again.
- An old `ct-ng` alias in `~/.zshrc` points to crosstool-NG 1.28. The T2 script calls ct-ng by its full path.

---

## T1: cross-compiling and QEMU

`./t1/t1-cross-qemu.sh bbb|rpi4`

- Same `hello.c` built three ways: native x86-64, ARM dynamic, ARM static, with the distribution's cross-compiler (`arm-linux-gnueabihf-gcc` or `aarch64-linux-gnu-gcc`).
- `file` shows `ARM, EABI5` (BBB) or `ARM aarch64` (Pi 4) for the ARM binaries and `x86-64` for the native one.
- QEMU **user mode** runs one ARM program on the PC:
  - dynamic binary: `qemu-arm -L /usr/arm-linux-gnueabihf ./hello_arm` (`-L` points to the ARM loader and libc);
  - static binary: `qemu-arm ./hello_arm_static` (the libc is inside, about 50 times bigger).
- If `binfmt_misc` has a `qemu-arm` entry, `./hello_arm` works without typing `qemu-arm`: the kernel hands ARM binaries to QEMU by itself. Without it you get `Exec format error`.
- QEMU **system mode** emulates a whole machine. It has no BeagleBone or Pi 4 model, so T3 uses `vexpress-a9` (ARMv7) and `virt` (AArch64).

## T2: my own toolchains (crosstool-NG 1.29.0)

`./t2/t2-toolchain.sh bbb|rpi4`

The script installs crosstool-NG 1.29.0 into `t2/ct-ng-1.29/`, loads `t2/<board>-defconfig`, builds the toolchain into `~/x-tools/<tuple>/`, then compiles a C and a C++ test and runs them with QEMU.

| | BeagleBone Black | Raspberry Pi 4 |
| --- | --- | --- |
| Tuple | `arm-cortex_a8-linux-gnueabihf` | `aarch64-rpi4-linux-gnu` |
| C library | glibc | glibc |
| Kernel headers | Linux 6.6 | Linux 6.6 |
| Languages | C, C++ (needed for Qt later) | C, C++ |
| Debug | cross-GDB + gdbserver, strace | cross-GDB + gdbserver, strace |
| Build time (4 jobs, 15 GB RAM) | 125 min | 66 min |

**Test results (BBB toolchain):**
```
arm-cortex_a8-linux-gnueabihf-gcc (crosstool-NG 1.29.0) 16.2.0
hello-bbb:     ELF 32-bit LSB executable, ARM, EABI5 ... interpreter /lib/ld-linux-armhf.so.3, for GNU/Linux 6.6.142
hello-bbb-cpp: ELF 32-bit LSB executable, ARM, EABI5 ... for GNU/Linux 6.6.142
Hello from my own toolchain
C++ OK, size=3
```
`for GNU/Linux 6.6.142` is the **minimum kernel** these binaries accept, because glibc was built against the 6.6 headers.

**What went wrong once:** the first build used 17 parallel jobs and ran out of memory while compiling GCC (the PC froze). Since then every build is capped at 4 jobs, and Docker containers are stopped before a big build.

## T3: a new system call

`./t3/t3-syscall.sh x86|bbb|rpi4`

A `helloworld` system call that prints `Hello World.` from the kernel and returns 0.

| Step | x86_64 (graded) | BBB (ARM 32-bit) | Pi 4 (AArch64) |
| --- | --- | --- | --- |
| Kernel | Linux 6.6 LTS | Linux 6.6 LTS | Linux 6.6 LTS |
| Patch | `0001-helloworld-syscall-x86_64.patch` | `0002-helloworld-syscall-arm.patch` | `0003-helloworld-syscall-arm64.patch` |
| Syscall table | `arch/x86/entry/syscalls/syscall_64.tbl` | `arch/arm/tools/syscall.tbl` | `include/uapi/asm-generic/unistd.h` (6.6) |
| Compiler | `gcc` | my `arm-cortex_a8-linux-gnueabihf-` | my `aarch64-rpi4-linux-gnu-` |
| Kernel config | `x86_64_defconfig` | `vexpress_defconfig` | `defconfig` |
| QEMU | `qemu-system-x86_64` + KVM | `qemu-system-arm -M vexpress-a9` | `qemu-system-aarch64 -M virt` |

Files changed in the kernel (x86_64): new folder `helloworld/` (`helloworld.c` with `SYSCALL_DEFINE0(helloworld)`, `Makefile` with `obj-y := helloworld.o`), `Kbuild` (`obj-y += helloworld/`), `Makefile` (`EXTRAVERSION`), `include/linux/syscalls.h` (prototype), `syscall_64.tbl` (number **454**: 453 is the last one used in 6.6).

The test program `program.c` calls `syscall(454)`, prints the return value, then powers the VM off. It is compiled `-static` and becomes `/init` of a one-file initramfs, so the VM runs nothing else. Expected console:
```
Linux version 6.6.x-hama ...
Run /init as init process
Hello World.
System call .: sys_helloworld :. returned 0
reboot: Power down
```

**Why QEMU and not `make install` on the PC:** a hand-built kernel installed as the PC's main kernel can leave it unbootable (no GRUB on Pop!_OS, old drivers, Secure Boot). In QEMU, a crash just closes a window. The teacher accepted QEMU + KVM and Linux 6.6.

**Do not run `program` on the PC itself:** on kernels 6.7 and newer, number 454 is `futex_wake`. A syscall number is part of the kernel ABI and differs between kernels and architectures.

## T4: Buildroot image

`./t4/t4-buildroot.sh bbb|rpi4` (add `menuconfig` as a second argument to change the config and save it)

- Buildroot **2025.02.6** (fixed tag: same input, same image), one output folder per board (`output-bbb/`, `output-rpi4/`).
- Config: my `t4/configs/<board>_defconfig` if present, otherwise Buildroot's `beaglebone_defconfig` / `raspberrypi4_64_defconfig`.
- BBB config from the Bootlin lab: Cortex-A8, EABIhf, kernel 6.12.47 `omap2plus`, DTB `ti/omap/am335x-boneblack`, U-Boot 2024.04 `am335x_evm` with SPL `MLO` + `u-boot.img`, BusyBox root filesystem.
- Optional `t4/external/` (BR2_EXTERNAL) for my own packages and the ARM syscall patch.
- The script does **not** write the SD card. It prints the `lsblk` + `dd` commands to type, because a wrong `/dev` name wipes a disk.

**BBB boot chain:** AM335x ROM → `MLO` (U-Boot SPL, sets up the DDR RAM) → `u-boot.img` → `extlinux/extlinux.conf` → `zImage` + `am335x-boneblack.dtb` → `/sbin/init` (BusyBox).

**Pi 4 boot chain:** EEPROM bootloader → `start4.elf` (GPU firmware) → `config.txt` → `Image` + `bcm2711-rpi-4-b.dtb` → `/sbin/init`.

---

## Build machine

- Pop!_OS, zsh, 15 GB RAM.
- **4 parallel jobs** and **one big build at a time**.

## References

- Bootlin, *Embedded Linux* and *Buildroot* training materials: https://bootlin.com/training/
- crosstool-NG: https://crosstool-ng.github.io/
- Linux kernel, adding a new system call: https://docs.kernel.org/process/adding-syscalls.html
- Buildroot manual: https://buildroot.org/downloads/manual/manual.html
- QEMU documentation: https://www.qemu.org/docs/master/
