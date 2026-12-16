# Embedded Linux on BeagleBone Black and Raspberry Pi 4

How to build every task of the project, step by step, and **what you must see** at the end of each step to know it worked. Each task has one script (`tN/*.sh`) for the **BeagleBone Black** (`bbb`) and the **Raspberry Pi 4** (`rpi4`), and `proof/proof.sh` checks the results.

| Task | What | Script |
| --- | --- | --- |
| T1 | Cross-compile a C program for ARM and run it with QEMU | `t1/t1-cross-qemu.sh <bbb\|rpi4>` |
| T2 | Build my own cross toolchain with crosstool-NG | `t2/t2-toolchain.sh <bbb\|rpi4>` |
| T3 | Add a system call to the Linux kernel, test it in QEMU | `t3/t3-syscall.sh <arm\|x86>` |
| T4 | Build a bootable Linux image with Buildroot | `t4/t4-buildroot.sh <bbb\|rpi4>` |
| Proof | Check every result, save evidence logs | `proof/proof.sh <task> <target>` |

The repository holds sources, configs, patches, scripts and notes. Source trees, toolchains and build outputs are not committed (see `.gitignore`): the scripts download and rebuild them.

---

## 0. Before you start

### The two boards

| | BeagleBone Black (`bbb`) | Raspberry Pi 4 (`rpi4`) |
| --- | --- | --- |
| SoC | TI AM335x | Broadcom BCM2711 |
| CPU | Cortex-A8, ARMv7, **32-bit**, hard-float | Cortex-A72, ARMv8, **64-bit** (AArch64) |
| Kernel `ARCH` | `arm` | `arm64` |
| My toolchain (T2) | `arm-cortex_a8-linux-gnueabihf` | `aarch64-rpi4-linux-gnu` |
| QEMU user mode | `qemu-arm` | `qemu-aarch64` |
| `file` says | `ELF 32-bit LSB ... ARM, EABI5` | `ELF 64-bit LSB ... ARM aarch64` |

### Host packages (Ubuntu / Pop!_OS)

```sh
sudo apt install build-essential git file bc flex bison cpio rsync wget unzip patch perl fdisk \
  libncurses-dev libssl-dev libelf-dev dwarves \
  gcc-arm-linux-gnueabihf gcc-aarch64-linux-gnu \
  qemu-user qemu-system-arm qemu-system-x86 \
  autoconf automake libtool libtool-bin gperf texinfo help2man gawk python3-dev picocom
```

### Get the repo and make the scripts executable

```sh
git clone https://github.com/HamaBytes/embedded-linux-bbb-labs.git
cd embedded-linux-bbb-labs
chmod +x t1/*.sh t2/*.sh t3/*.sh t4/*.sh proof/*.sh
```

### Rules every script follows

- Stops at the first error (`set -euo pipefail`) and says what is missing.
- Can be run again: finished steps (clone, toolchain, patch, config) are detected and skipped.
- Prints each important command before running it (`$ ...`), so the output can be shown as a demo.
- Uses **4 parallel jobs** (`JOBS=2 ./t4/t4-buildroot.sh bbb` to change it). An earlier build with 17 jobs ran out of memory on a 15 GB PC.
- Puts `/usr/bin` first in `PATH`, so the distro's GNU `make` is used (STM32CubeCLT ships its own `make`).

---

## T1: cross-compiling and QEMU

**Build:**
```sh
./t1/t1-cross-qemu.sh bbb
./t1/t1-cross-qemu.sh rpi4
```
Time: a few seconds. Output folder: `t1/build-<board>/`.

**What the script does:** builds `t1/hello.c` three ways (native x86-64, ARM dynamic, ARM static) with the distribution's cross-compiler (`arm-linux-gnueabihf-gcc` or `aarch64-linux-gnu-gcc`), shows them with `file`, then runs them.

**What you must see (BBB):**
```
hello_native:     ELF 64-bit LSB pie executable, x86-64, ... dynamically linked
hello_arm:        ELF 32-bit LSB pie executable, ARM, EABI5, ... dynamically linked, interpreter /lib/ld-linux-armhf.so.3
hello_arm_static: ELF 32-bit LSB executable, ARM, EABI5, ... statically linked

$ qemu-arm -L /usr/arm-linux-gnueabihf t1/build-bbb/hello_arm
Hello world! Built for ARMv7 32-bit
$ qemu-arm t1/build-bbb/hello_arm_static
Hello world! Built for ARMv7 32-bit
[ok] T1 done for bbb
```
For `rpi4`: `ARM aarch64` in `file`, `qemu-aarch64`, and `Built for ARMv8 64-bit (AArch64)`.

**Why:**
- The PC is x86-64, the boards are ARM: a *cross*-compiler runs on x86 and produces ARM code.
- The dynamic binary needs the ARM loader and C library: `-L` tells QEMU where they are. The static binary carries its own C library (about 50 times bigger) and needs nothing.
- If `/proc/sys/fs/binfmt_misc/qemu-arm` exists, `./hello_arm` runs without typing `qemu-arm`: the kernel hands ARM binaries to QEMU itself. Without it: `Exec format error`.

---

## T2: my own cross toolchains (crosstool-NG 1.29.0)

**Build:**
```sh
./t2/t2-toolchain.sh bbb      # about 2 hours with 4 jobs
./t2/t2-toolchain.sh rpi4     # about 1 hour
```
Never at the same time as another big build. If the toolchain is already in `~/x-tools/<tuple>/`, the build is skipped and only the tests run (`FORCE=1` to rebuild).

**What the script does:**
1. Clones crosstool-NG, checks out tag `crosstool-ng-1.29.0`, installs it into `t2/ct-ng-1.29/`.
2. In `t2/<board>/`: `ct-ng defconfig` turns my saved `defconfig` into a full `.config`, then `ct-ng build.4`.
3. Compiles `t2/hello.c` and `t2/hello.cpp` with the new toolchain and runs them in QEMU.

| My choices | BeagleBone Black | Raspberry Pi 4 |
| --- | --- | --- |
| Tuple | `arm-cortex_a8-linux-gnueabihf` | `aarch64-rpi4-linux-gnu` |
| CPU | `cortex-a8`, hard-float, VFPv3 | `cortex-a72` |
| C library | glibc | glibc |
| Kernel headers | Linux 6.6 | Linux 6.6 |
| Languages | C, C++ (needed for Qt later) | C, C++ |
| Debug tools | cross-GDB + gdbserver, strace | cross-GDB + gdbserver, strace |

**What you must see (BBB):**
```
$ arm-cortex_a8-linux-gnueabihf-gcc --version
arm-cortex_a8-linux-gnueabihf-gcc (crosstool-NG 1.29.0) 16.2.0
hello-bbb:     ELF 32-bit LSB executable, ARM, EABI5 ... interpreter /lib/ld-linux-armhf.so.3, for GNU/Linux 6.6.142
hello-bbb-cpp: ELF 32-bit LSB executable, ARM, EABI5 ... for GNU/Linux 6.6.142
Hello from my own toolchain
C++ OK, size=3
[ok] T2 done for bbb: arm-cortex_a8-linux-gnueabihf works for C and C++
```
`for GNU/Linux 6.6.142` is the **minimum kernel** these binaries accept: glibc was built against the 6.6 headers.

**If the build fails:** read the **first** error in `t2/<board>/build.log`.

---

## T3: a new system call, `lab_hello`

```c
SYSCALL_DEFINE1(lab_hello, int, x)        /* kernel/sys.c */
{
    pr_info("lab_hello: called by PID %d with x=%d\n", task_pid_nr(current), x);
    return 2L * x;
}
```

| File changed in Linux 6.6.164 | Why |
| --- | --- |
| `kernel/sys.c` | the function itself, `SYSCALL_DEFINE1` = 1 argument |
| `include/linux/syscalls.h` | the prototype `asmlinkage long sys_lab_hello(int x);` |
| `arch/arm/tools/syscall.tbl` | `453  common  lab_hello  sys_lab_hello`: number 453 on 32-bit ARM |

The change is saved as `t3/patches/lab_hello-6.6.164.patch`. The test program `t3/tests/test_lab_hello.c` calls `syscall(453, 21)` and expects **42**.

**Build and test:**
```sh
./t3/t3-syscall.sh arm     # ARMv7 kernel with my BBB toolchain, QEMU vexpress-a9, runs the test
./t3/t3-syscall.sh x86     # x86_64 kernel from the same tree, QEMU + KVM, BusyBox shell
```
Kernel build: 15 to 40 minutes the first time, seconds after that.

**What the script does:**
1. Clones Linux at tag `v6.6.164` into `t3/linux-6.6/` (once), and applies my patch if the syscall is not there yet.
2. Builds out of tree, one folder per architecture: `make O=t3/build/qemu-arm ARCH=arm CROSS_COMPILE=arm-cortex_a8-linux-gnueabihf- multi_v7_defconfig zImage dtbs`. `multi_v7` covers both QEMU's vexpress board and the BBB's AM335x, so the same kernel can boot on both.
3. Checks `System.map` for `sys_lab_hello`.
4. ARM: builds a tiny initramfs with two static programs: `/init` (`t3/tests/init.c`: runs the test, then powers off) and `/test_lab_hello`.
5. Boots it in QEMU and saves the console in `t3/qemu-<target>.log`.

**What you must see (`arm`):**
```
Linux version 6.6.164 ... (built with arm-cortex_a8-linux-gnueabihf-gcc) ...
Run /init as init process
Calling lab_hello(21)...
lab_hello: called by PID <n> with x=21        <- printed by the kernel (pr_info)
Returned value: 42                            <- returned to user space
SUCCESS: lab_hello works!
init: test exited with code 0, powering off
reboot: Power down
[ok] T3 done: lab_hello(21) returned 42 inside QEMU
```

**What you must see (`x86`):**
```
Linux version 6.6.164 ...
 Welcome to my Linux 6.6 OS
 Running inside QEMU + KVM
Kernel successfully booted!
Entering BusyBox shell...
```
On x86 the syscall is compiled in (`__x64_sys_lab_hello` in `System.map`) but has no number in `syscall_64.tbl`, so it cannot be called there. 453 on x86_64 is already `map_shadow_stack`.

**Why QEMU and not `make install` on the PC:** a hand-built kernel installed as the PC's main kernel can leave it unbootable. In QEMU a crash just closes a window.

**Do not run the test program on the PC:** a syscall number is part of each kernel's ABI. 453 means something else on other kernels and architectures.

---

## T4: Buildroot image

**Build:**
```sh
./t4/t4-buildroot.sh bbb
./t4/t4-buildroot.sh rpi4
./t4/t4-buildroot.sh bbb menuconfig     # change the config first
```
First build: 30 to 90 minutes. After that, only what changed.

**What the script does:**
1. Clones Buildroot into `t4/buildroot/` at the exact commit I built with (`8356a817`, 7 Dec 2026), so every package version is the same.
2. Loads my config `t4/configs/<board>_defconfig`. If it is missing, it starts from Buildroot's `beaglebone_defconfig` or `raspberrypi4_64_defconfig`.
3. Builds. BBB result in `t4/buildroot/output/images/`, Pi 4 result in `t4/buildroot/output-rpi4/images/`.
4. Saves the config back to `t4/configs/<board>_defconfig` (commit it).
5. Prints the commands to write the SD card. It never writes the card itself: a wrong `/dev` name wipes a disk.

**BBB configuration:** Cortex-A8, EABIhf, Bootlin external glibc toolchain, Linux 6.18.56 `omap2plus` with the `am335x-boneblack` device tree, U-Boot `am335x_evm` with SPL, BusyBox root filesystem, `genimage` for `sdcard.img`.

**What you must see (BBB), in `t4/buildroot/output/images/`:**
```
MLO                    U-Boot SPL: loaded by the AM335x boot ROM, sets up the DDR RAM
u-boot.img             full U-Boot, loaded by MLO
zImage                 the kernel
am335x-boneblack.dtb   hardware description of the board
extlinux/extlinux.conf tells U-Boot which kernel, DTB and root partition to use
rootfs.ext4 / rootfs.tar   root filesystem
sdcard.img             everything above in one image: FAT boot partition + ext4 root partition
```

**Write the SD card and boot:**
```sh
lsblk                                    # before AND after inserting the card: find /dev/sdX
sudo dd if=t4/buildroot/output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
picocom -b 115200 --logfile t4/boot-bbb.log /dev/ttyUSB0
```
Hold the S2 button (boot from SD), power the board. **On the serial console you must see:**
```
U-Boot SPL 20xx.xx ...
U-Boot 20xx.xx ...
Starting kernel ...
Linux version 6.18.56 ...
Run /sbin/init as init process
Welcome to Buildroot
buildroot login:
```
Log in as `root`. `uname -a` shows `armv7l`.

**Pi 4:** the result is `Image` (64-bit kernel), `bcm2711-rpi-4-b.dtb`, the GPU firmware files (`start4.elf`, `fixup4.dat`, `config.txt`) and `sdcard.img`. The Pi needs no MLO: its EEPROM bootloader reads `start4.elf` and `config.txt` from the FAT partition. Serial console: a 3.3 V USB-serial cable on GPIO 14/15 (pins 8 and 10), 115200 baud. `uname -a` shows `aarch64`.

---

## Proof that it works

`./proof/proof.sh` checks the results of each task without rebuilding anything big. It prints `PASS` or `FAIL` for every check and saves the output in `proof/logs/<task>-<target>-<date>.txt`. Commit those logs: they are the evidence for the report.

```sh
./proof/proof.sh t1 both     # cross-compilers, file formats, QEMU runs
./proof/proof.sh t2 both     # ct-ng 1.29.0, CPU, float, glibc, headers 6.6, C and C++ run in QEMU
./proof/proof.sh t3 arm      # syscall in the 3 kernel files, System.map, fresh QEMU boot: 42 + SUCCESS
./proof/proof.sh t3 x86      # x86 kernel boots in QEMU
./proof/proof.sh t4 bbb      # config, MLO / u-boot.img / zImage / dtb / sdcard.img, ARM BusyBox, serial boot log
./proof/proof.sh all         # everything
```

Every log ends with a line like `RESULT t1 bbb: 15 passed, 0 failed`.

---

## Repository layout

```
scripts/common.sh       shared settings: board -> CPU, toolchain, QEMU; job limit; checks
t1/  hello.c, t1-cross-qemu.sh
t2/  bbb/defconfig, rpi4/defconfig, hello.c, hello.cpp, t2-toolchain.sh
t3/  patches/, tests/ (test_lab_hello.c, init.c), build/rootfs/ (x86 BusyBox initramfs), t3-syscall.sh
t4/  configs/, t4-buildroot.sh
proof/  proof.sh, logs/
```

## References

- Bootlin, *Embedded Linux* and *Buildroot* training materials: https://bootlin.com/training/
- crosstool-NG: https://crosstool-ng.github.io/
- Linux kernel, adding a new system call: https://docs.kernel.org/process/adding-syscalls.html
- Buildroot manual: https://buildroot.org/downloads/manual/manual.html
- QEMU documentation: https://www.qemu.org/docs/master/
