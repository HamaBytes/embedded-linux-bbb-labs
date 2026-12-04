# Section 0 — Answer key

**Lesson:** `S00-boot-chain.md`. Open this file **only after** writing all your answers.

**How to score:** 1 point per answer that contains the key idea (in **bold** below), 0.5 if it is partly there. Your wording can differ and still be right. For each wrong or incomplete answer, write the correct version by hand next to yours and note *why* you missed it. Then copy your score into `progress.md`.

---

**1.** Any three: **different CPU architecture** (ARM, RISC-V… vs x86) so you **cross-compile**; **limited resources** (RAM, storage, power); **you build the whole system** yourself instead of installing a distribution; **no BIOS/UEFI**, the boot chain is SoC-specific (ROM code + U-Boot); hardware is **described by a device tree**, not discovered; often **no screen/keyboard**, the interface is a serial console or network; built for **one product's job**.

**2.** Building on one machine (the **host**: your x86-64 PC) programs that run on another architecture (the **target**: the ARM Cortex-A8 of the BBB). Needed because the target is **too slow or too small** to compile, and you may not want development tools on it [p. 50].

**3.** **Toolchain**: compiler running on the host, generating target code. **Bootloader**: started by the hardware, basic init, loads and starts the kernel. **Kernel**: process and memory management, network stack, drivers, system calls. **C library**: interface between applications and the kernel. **Libraries and applications**: in-house or third-party. A **BSP** (Board Support Package) = **a bootloader and a kernel with the right drivers for one board** [p. 39–40].

**4.** Programs are **compiled and linked against** the C library in the toolchain (headers + library), and at run time a dynamically linked program needs **the same C library present on the target**. Same library, two places: build time (toolchain sysroot) and run time (rootfs).

**5.** Linux does **not run on small 8- or 16-bit microcontrollers**. A very basic system works in **8 MB of RAM**, a realistic one needs **at least 32 MB** [p. 31–32]. Choose an RTOS on a microcontroller when the device needs **very low power, hard real-time, instant boot, or has only KB of RAM**. Example: a battery-powered temperature sensor, a motor controller, a smartwatch's sensor hub.

**6.**

| Stage | Stored in | Runs from | Loads next | BBB file |
| --- | --- | --- | --- | --- |
| ROM code | Inside the SoC | ROM | first stage | — |
| First stage (SPL / TF-A BL2) | SD / eMMC / flash, at a SoC-defined place | Internal SRAM | second stage | `MLO` |
| (Secure firmware, optional) | boot storage | DDR or SRAM, stays resident | — | none |
| U-Boot | SD / eMMC / flash | DDR | kernel + .dtb (+ initramfs) | `u-boot.img` |
| Kernel | storage, or TFTP | DDR | rootfs, then init | `zImage` + `am335x-boneblack.dtb` |
| init | Rootfs | DDR (user space) | services, shell, application | `/sbin/init` |

**7.** At power-on the **DDR controller is not initialised**: external RAM is unusable. The ROM can only load into the **small internal SRAM**, too small for full U-Boot. The **first stage fits in SRAM, initialises the DDR**, then loads the big bootloader into DDR [p. 98, 101]. Exception: on **NXP i.MX6** the image header gives the ROM the DDR settings, so the ROM loads U-Boot directly into DDR [p. 121].

**8.** `MLO` is the **U-Boot SPL with a header** (image size + load address) that the AM335x ROM code understands. On the microSD it must be a file named `MLO` in the **first, FAT-formatted, bootable (active) partition** (it can also be at fixed raw sectors).

**9.** The default boot order tries the **eMMC before the microSD**; the eMMC has a valid MLO, so the ROM never looks at the card. **Hold the S2 boot button while powering on** (or erase the bootloader on the eMMC, which you should not do yet).

**10.** The **kernel image** and the **device tree blob (.dtb)**. ARM32: **`bootz <kernel addr> - <dtb addr>`** (`zImage`, `-` = no initramfs). ARM64 (and RISC-V): **`booti`** (uncompressed `Image`). (`bootm` is for legacy U-Boot images / FIT.) [p. 152, 213]

**11.** A **data structure describing the board's non-discoverable hardware** (CPU, memory, peripherals, addresses, interrupts, pins), written as `.dts`, compiled to `.dtb`, passed by the bootloader. Embedded SoCs have **no discovery mechanism**; PCs get the same information from **ACPI tables** provided by the firmware [p. 95, 211]. One kernel image can then support many boards with different `.dtb` files.

**12.** `bootargs` is the **kernel command line**, set in U-Boot and passed to the kernel.
- `console=ttyS0,115200n8`: send kernel messages and the console to serial port ttyS0, 115200 baud, no parity, 8 data bits.
- `root=/dev/mmcblk0p2`: the root filesystem is partition 2 of MMC device 0 (usually the microSD on the BBB).
- `rw`: mount it read-write.
- `rootwait`: wait until the root device appears (MMC is detected asynchronously) instead of panicking immediately.

**13.** Order: **`init=`** if given, otherwise **`/sbin/init`, `/etc/init`, `/bin/init`, `/bin/sh`**; with an initramfs only **`/init`** (or `rdinit=`) [p. 243]. None found: **kernel panic**. Init exits: **kernel panic** too ("Attempted to kill init!"). PID 1 must never exit; it starts everything and adopts orphaned processes. Common inits: BusyBox init, systemd.

**14.** A **compressed CPIO archive** (built into the kernel or loaded by the bootloader) **extracted into RAM** as the root filesystem. Uses: **very fast boot of small systems**, and **an intermediate step** that loads the drivers needed for the real root filesystem, then switches to it (`switch_root`) [p. 230, 245].

**15.** BIOS/UEFI firmware ≈ **ROM code + first stage** (hardware and RAM init). GRUB ≈ **U-Boot**. Kernel ≈ **kernel** (same Linux source). systemd ≈ **init** (BusyBox init or systemd).

**16.** A firmware that runs in the **secure world** and **stays resident after Linux starts**, in memory Linux cannot access. It **provides services Linux cannot perform directly** (PSCI: CPU on/off, reset; SCMI: clocks, power) and can run a trusted OS (**OP-TEE**). **TF-A** is the reference implementation. It is **mandatory on ARMv8** and on some ARMv7 platforms [p. 111–116].

**17.** **EL3**: secure firmware (secure monitor). **EL2**: hypervisor. **EL1**: Linux kernel. **EL0**: user-space applications [p. 112].

**18.** To **flash a board whose bootloader is missing or broken**: the ROM code receives a bootloader over **UART or USB** into RAM, which can then reflash the storage [p. 102]. Tools: STM32CubeProgrammer, NXP `uuu`, SAM-BA, `sunxi-fel`, or **Snagboot** (vendor-agnostic).

**19.** **J1 pin 1 = GND, pin 4 = board RX (connect cable TX), pin 5 = board TX (connect cable RX).** **3.3 V** levels, **115200 baud 8N1**. A 5 V cable can **damage the AM3358's UART pins** (they are not 5 V tolerant). Never connect the cable's VCC wire.

**20.** The syscall lives **in the kernel** (stage 4): it is a kernel patch, called from user space through the syscall interface (normally via the C library), and the test program in the rootfs uses it. **Buildroot and Yocto build all the components**: they can build or reuse the toolchain, build the bootloader (MLO + u-boot.img), the kernel (with your syscall patch) + dtb, and the rootfs, and output a bootable SD card image.

**21 (bonus).** The SPL ran (so the ROM and the SPL are fine) but **U-Boot proper never started**. Likely causes: **`u-boot.img` missing, corrupt or from a different U-Boot version than MLO**; **DDR initialisation failed** (wrong board config in SPL), so the copy into DDR crashed; the SPL looked on a different boot device than the one holding `u-boot.img`.

**22 (bonus).** U-Boot handed over, but you see no kernel output. Most likely: **wrong or missing `console=` in bootargs** (the kernel is running but printing elsewhere), or **wrong/missing device tree** (wrong `.dtb`, or it was loaded at an address that overlaps the kernel), so the kernel dies before the console driver starts. Less likely: kernel built for another platform.

---

## Practice checks (read only if stuck for more than 10 minutes)

- **7.1a:** on most x86 PCs `/boot` has no `.dtb` because hardware is described through **ACPI** and discovered through **PCI**. `/sys/firmware/efi` exists only on a UEFI boot. PID 1 is usually `systemd`; most desktop distributions use an initramfs.
- **7.1b:** the version header encodes `LINUX_VERSION_CODE`: `(major << 16) + (minor << 8) + patch`. 6.6.x → starts with `0x0606..`. Look for `libc.so` or `libc.a` under the sysroot's `lib` or `usr/lib`.
- **7.1c:** `./hello` on x86 fails with **"Exec format error"**: the kernel refuses an ELF whose machine is ARM (unless `binfmt_misc` + qemu-user is installed, in which case it runs: on your Pop!_OS PC it does, see Section 1). `readelf -A` should show `Tag_CPU_name: "cortex-a8"` (or `7-A`) and `Tag_ABI_VFP_args: VFP registers`.
- **7.1d:** MLO bytes 0–3 = image size (file size minus the 8-byte header), bytes 4–7 = load address `0x402F0400`, which is **internal SRAM**, not DDR (`0x80000000`). That is the SPL story in two numbers.
- **7.2b:** order in the log: `U-Boot SPL 2024.04 ...` → `U-Boot 2024.04 ...` → `Hit any key to stop autoboot` → `Starting kernel ...` → `Booting Linux on physical CPU 0x0` → `VFS: Mounted root ...` → `Run /sbin/init as init process` (exact lines depend on the installed system).
- **7.2d:** the SPL prints the boot device (e.g. `Trying to boot from MMC1` / `MMC2`). In U-Boot's numbering `mmc 0` is usually the microSD and `mmc 1` the eMMC.
