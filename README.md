# Embedded Linux on BeagleBone Black and Raspberry Pi 4

From a bare cross-compiler to **one SD card that boots two boards**, built step by step with crosstool-NG, the Linux kernel, U-Boot, Buildroot and Yocto.

This repository holds my **sources, configs, scripts and notes**. It does not hold the big source trees or build outputs (see `.gitignore`): every result here can be rebuilt from the configs.

## Goals

1. **One SD card** that boots the **BeagleBone Black** (Buildroot *or* Yocto, picked from a U-Boot menu) **and the Raspberry Pi 4**.
2. **My own Linux system call** running on those systems.
3. **A Qt 6 / C++ car dashboard** running on the boards.
4. **Understand every layer**: boot ROM → bootloader → kernel → init → application.

The course tasks below are checkpoints on the way to these goals, not the goal itself.

## Path

| Step | What | Status |
| --- | --- | --- |
| T1 | Cross-compile C for ARM, run it with QEMU | ✅ works, demo script being finished |
| T2 | Build my own cross toolchains with crosstool-NG | ✅ BBB toolchain built + tested · ✅ Pi 4 toolchain built |
| T3 | Add a system call to the Linux kernel (x86_64 in QEMU, then ARM) | ⏳ in progress |
| T4 | Minimal Linux image for the BBB with Buildroot | ⏳ next |
| T5 | Linux distribution for the BBB and the Pi 4 with Yocto | ⏳ |
| T6 | Dual-boot SD card, validation tests, report | ⏳ |

## Repository layout

```
t1/   cross-compiling + QEMU demo (hello.c, t1-demo.sh)
t2/   toolchain configs (bbb-defconfig, rpi4-defconfig) and test programs
t3/   system call patch and test program
t4/   Buildroot external tree (BR2_EXTERNAL), board files, packages
t5/   Yocto layer (meta-*), recipes
t6/   SD card layout, boot menu, test results
```

## T1: cross-compiling and QEMU

- Same `hello.c` built three ways: native x86-64, ARM dynamic, ARM static.
- `file` shows `ARM, EABI5` for the ARM binaries and `x86-64` for the native one.
- ARM binaries run on the PC with QEMU user mode:
  ```sh
  qemu-arm -L /usr/arm-linux-gnueabihf ./hello_arm   # dynamic: needs the ARM libc
  ./hello_arm_static                                  # static: libc is inside the binary
  ```
- Note: on this PC, `binfmt_misc` hands ARM binaries to QEMU automatically, so `./hello_arm` starts QEMU by itself instead of failing with "exec format error". See `/proc/sys/fs/binfmt_misc/qemu-arm`.

## T2: my own toolchains (crosstool-NG 1.29.0)

| | BeagleBone Black | Raspberry Pi 4 |
| --- | --- | --- |
| Tuple | `arm-cortex_a8-linux-gnueabihf` | `aarch64-rpi4-linux-gnu` |
| CPU | Cortex-A8, ARMv7, 32-bit | Cortex-A72, ARMv8, 64-bit |
| Float | hard-float, VFPv3 | built in (AArch64) |
| C library | glibc | glibc |
| Kernel headers | Linux 6.6 | Linux 6.6 |
| Languages | C, C++ | C, C++ |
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

**Rebuild a toolchain:**
```sh
git clone https://github.com/crosstool-ng/crosstool-ng.git
cd crosstool-ng && git checkout crosstool-ng-1.29.0
./bootstrap && ./configure --prefix=$PWD/../ct-ng-1.29 && make && make install
export PATH=$PWD/../ct-ng-1.29/bin:$PATH
mkdir ../bbb && cd ../bbb
cp ../bbb-defconfig defconfig && ct-ng defconfig && ct-ng build
```
Same for the Pi 4 with `rpi4-defconfig`. Result goes to `~/x-tools/<tuple>/`.

**Test it:**
```sh
SYSROOT=$(arm-cortex_a8-linux-gnueabihf-gcc -print-sysroot)
qemu-arm -L $SYSROOT ./hello-bbb
SYSROOT=$(aarch64-rpi4-linux-gnu-gcc -print-sysroot)
qemu-aarch64 -L $SYSROOT ./hello-rpi4
```

## T3: a new system call

Plan: a `helloworld` syscall that prints "Hello World" from the kernel.
1. x86_64, Linux 6.6 LTS, tested in `qemu-system-x86_64` with a tiny initramfs.
2. Same syscall ported to ARM (`arch/arm/tools/syscall.tbl`), applied by Buildroot and Yocto to the BBB kernel.

## T4 to T6 (planned)

- **T4 Buildroot 2025.02.x** for the BBB: kernel 6.12 (`omap2plus`), U-Boot 2024.04 (`MLO` + `u-boot.img`), my T2 toolchain as external toolchain, syscall patch, `BR2_EXTERNAL` tree.
- **T5 Yocto 6.0 "Wrynose"**: `beaglebone-yocto` and `raspberrypi4-64`, own layer with a Hello World recipe and the syscall patch.
- **T6** one SD card:

  | Partition | Content |
  | --- | --- |
  | p1 FAT32 | BBB: `MLO`, `u-boot.img`, kernels, DTBs, `extlinux/` · Pi 4: `start4.elf`, `config.txt`, `u-boot.bin`, kernel, DTB |
  | p2 ext4 | BBB Buildroot rootfs |
  | p3 ext4 | BBB Yocto rootfs |
  | p5, p6 ext4 | Pi 4 rootfs |

  Each board's boot ROM looks for different files on the same FAT partition, so both can boot from one card.

## Build machine

- Pop!_OS, zsh, 15 GB RAM.
- Always **4 parallel jobs** and **one big build at a time**: an earlier build with 17 jobs ran out of memory and froze the PC.

## References

- Bootlin, *Embedded Linux* and *Buildroot* training materials: https://bootlin.com/training/
- crosstool-NG: https://crosstool-ng.github.io/
- QEMU documentation: https://www.qemu.org/docs/master/
- Yocto Project documentation: https://docs.yoctoproject.org/
