# Section 0 — Answer key

Open this **only after** writing all your answers. For each wrong or incomplete answer, write the correct version by hand next to yours and note *why* you missed it.

Model answers are short; your answer can be different and still right if it contains the key idea in **bold**.

---

**1.** Any three: **different CPU architecture** (ARM vs x86) so you cross-compile; **limited resources** (RAM, storage, power); **you build the whole system** yourself instead of installing a distribution; **no BIOS/UEFI**, the boot chain is SoC-specific; often **no screen/keyboard**, the interface is a serial console or network; built for **one product's job**.

**2.** Building on one machine (the **host**: your x86-64 PC) programs that run on another architecture (the **target**: the ARM Cortex-A8 of the BBB). Needed because the target is too slow/small to compile, and the host's compiler produces x86 code.

**3.** **Toolchain**: compiler, linker, C library and kernel headers that produce ARM binaries. **Bootloader**: initialises hardware (clocks, DDR), loads kernel + device tree, starts the kernel. **Kernel**: manages CPU, memory, processes, drivers, filesystems, provides system calls. **Root filesystem**: all user-space files: init, shell, libraries, configs, applications.

**4.** Programs are **compiled and linked against** the C library in the toolchain (headers + library), and at run time a dynamically linked program needs **the same C library present on the target**. Same library, two places: build time (toolchain sysroot) and run time (rootfs).

**5.** When the device needs **very low power, hard real-time response, instant boot, or has no MMU and only KB of RAM**. Example: a battery-powered temperature sensor, a motor controller, a smartwatch's sensor hub. Linux would be overkill.

**6.**

| Stage | Stored in | Runs from | Loads next |
| --- | --- | --- | --- |
| ROM code | Inside the AM3358 (mask ROM) | ROM | MLO (SPL) |
| SPL / MLO | microSD or eMMC (FAT partition or raw) | Internal SRAM | u-boot.img |
| U-Boot | microSD or eMMC | DDR | zImage + .dtb (+ initramfs) |
| Kernel | microSD/eMMC, or TFTP | DDR | rootfs, then init |
| init | Rootfs (`/sbin/init`) | DDR (user space) | services, shell, application |

**7.** At power-on the **DDR controller is not initialised**: external RAM is unusable. The ROM can only use the **small internal SRAM** (~100 KB), too small for full U-Boot. The **SPL fits in SRAM, initialises clocks and DDR**, then loads full U-Boot into DDR.

**8.** `MLO` is the **SPL with a header** (image size + load address) that the ROM code understands. On the microSD it must be a file named `MLO` in the **first, FAT-formatted, bootable (active) partition** (it can also be at fixed raw sectors).

**9.** The default boot order tries the **eMMC before the microSD**; the eMMC has a valid MLO, so the ROM never looks at the card. **Hold the S2 boot button while powering on** (or erase the bootloader on the eMMC, which you should not do yet).

**10.** The **kernel image (zImage)** and the **device tree blob (.dtb)**. Started with **`bootz <kernel addr> - <dtb addr>`** (the `-` means no initramfs). (`bootm` is for uImage/FIT, `booti` for arm64 Image.)

**11.** A **data structure describing the board's hardware** (CPU, memory, peripherals, addresses, interrupts, pins), written as `.dts`, compiled to `.dtb`, passed by the bootloader. ARM SoCs have **no discovery mechanism** like PCI/ACPI on PCs, so the kernel must be told what exists. One kernel image can then support many boards with different `.dtb` files.

**12.** `bootargs` is the **kernel command line**, set in U-Boot and passed to the kernel.
- `console=ttyS0,115200n8`: send kernel messages and the console to serial port ttyS0, 115200 baud, no parity, 8 data bits.
- `root=/dev/mmcblk0p2`: the root filesystem is partition 2 of MMC device 0 (usually the microSD on the BBB).
- `rw`: mount it read-write.
- `rootwait`: wait until the root device appears (MMC is detected asynchronously) instead of panicking immediately.

**13.** No working init: **kernel panic** ("No working init found"). Init exits: **kernel panic** too ("Attempted to kill init!"). PID 1 must never exit.

**14.** PID 1 is **the first user-space process**, started by the kernel; it starts everything else and adopts orphaned processes. Common: **BusyBox init**, **systemd**, also SysV init, or a custom program.

**15.** UEFI firmware ≈ **ROM code + SPL** (hardware init, RAM init). GRUB ≈ **U-Boot**. Kernel ≈ **kernel** (same Linux). systemd ≈ **init** (BusyBox init or systemd on the BBB).

**16.** `arm` = **architecture**; `training` = **vendor** (free text, chosen in the config); `linux` = **OS** the code runs on; `musleabihf` = **C library musl** + **ARM EABI, hard-float** calling convention (floating-point values passed in FPU registers).

**17.** The AM3358 is a **Cortex-A8 with a VFPv3 FPU**; targeting it lets GCC use exactly those instructions, and hard float makes floating-point code faster. Built for a CPU with extra features (e.g. ARMv8 instructions), the binary would crash with **"Illegal instruction"** on the BBB.

**18.** A static binary **contains the C library code inside it**: it needs **no shared libraries or dynamic loader** on the target. It runs on an empty rootfs, and `qemu-arm` can run it without an ARM sysroot (`-L`).

**19.** **J1 pin 1 = GND, pin 4 = board RX (connect cable TX), pin 5 = board TX (connect cable RX).** **3.3 V** levels, **115200 baud 8N1**. A 5 V cable can **damage the AM3358's UART pins** (they are not 5 V tolerant). Never connect the cable's VCC wire.

**20.** The syscall lives **in the kernel** (stage 4): it is a kernel patch, called from user space through the syscall interface, and the test program in the rootfs uses it. **Buildroot and Yocto build all four components**: they can build or reuse the toolchain, build U-Boot (MLO + u-boot.img), the kernel (with your syscall patch) + dtb, and the rootfs, and output a bootable SD card image.

**21 (bonus).** The SPL ran (so the ROM and the SPL are fine) but **U-Boot proper never started**. Likely causes: **`u-boot.img` missing, corrupt or from a different U-Boot version than MLO**; **DDR initialisation failed** (wrong board config in SPL), so the copy into DDR crashed; the SPL looked on a different boot device than the one holding `u-boot.img`.

**22 (bonus).** U-Boot handed over, but you see no kernel output. Most likely: **wrong or missing `console=` in bootargs** (the kernel is running but printing elsewhere), or **wrong/missing device tree** (wrong `.dtb`, or it was loaded at an address that overlaps the kernel), so the kernel dies before the console driver starts. Less likely: kernel built for another platform.

---

## Practice hints (read only if stuck for more than 10 minutes)

- **6.1a:** on most x86 PCs `/boot` has no `.dtb` because hardware is discovered through **ACPI/PCI**. PID 1 is usually `systemd`.
- **6.1b:** the version header encodes `LINUX_VERSION_CODE`: `(major << 16) + (minor << 8) + patch`. 6.6.x → starts with `0x0606..`. Look for `libc.so` or `libc.a` under the sysroot's `usr/lib`.
- **6.1c:** `./hello` on x86 fails with **"Exec format error"**: the kernel refuses an ELF whose machine is ARM (unless `binfmt_misc` + qemu-user is installed, in which case it runs: find out why!). `readelf -A` should show `Tag_CPU_name: "cortex-a8"` (or `7-A`) and `Tag_ABI_VFP_args: VFP registers`.
- **6.1d:** MLO bytes 0–3 = image size (file size minus the 8-byte header), bytes 4–7 = load address `0x402F0400`, which is **internal SRAM**, not DDR (`0x80000000`). That is the SPL story in two numbers.
- **6.2b:** order in the log: `U-Boot SPL 2024.04 ...` → `U-Boot 2024.04 ...` → `Hit any key to stop autoboot` → `Starting kernel ...` → `Booting Linux on physical CPU 0x0` → `VFS: Mounted root ...` → `Run /sbin/init as init process` (exact lines depend on the installed system).
- **6.2d:** the SPL prints the boot device (e.g. `Trying to boot from MMC1` / `MMC2`). In U-Boot's numbering `mmc 0` is usually the microSD and `mmc 1` the eMMC.
