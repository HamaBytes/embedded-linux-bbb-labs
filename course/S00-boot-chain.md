# Section 0 — What embedded Linux is, and how embedded systems boot

| | |
| --- | --- |
| **Module link** | AA1 (describe how an embedded Linux system is built) |
| **Time** | 75 minutes |
| **Needs the board?** | Parts 1–6 and practice 7.1: no. Practice 7.2 (serial console, boot log): yes, plus a 3.3 V USB-serial cable |
| **Rule** | No AI, no copy-paste of answers. Pen and paper for the questions, your own hands on the keyboard for the practice |
| **Answer key** | `S00-boot-chain-answers.md`. Open it only after you have written every answer |
| **Progress tracker** | `progress.md`, row 0. Update it at the end of the session |
| **Source** | Bootlin *Embedded Linux system development* slides (`embedded-linux-slides.pdf`), pages 18–46, 86–124, 168–170, 211–245. Page numbers are given as **[p. N]** |
| **Lab board** | The concepts are general. Every **🔧 On your BBB** box shows what they look like on the BeagleBone Black (TI AM335x) used in the labs |

> **Diagrams:** they are written in Mermaid. They render in VS Code (Markdown Preview Mermaid Support extension), on GitHub/GitLab, or at mermaid.live. The most important ones also have a plain-text version.

## Résumé: the 8 things to remember

1. **Embedded Linux** = the Linux kernel and other open-source components used in embedded systems [p. 21]. It runs on many architectures (ARM, RISC-V, x86, PowerPC, MIPS…), but not on 8/16-bit microcontrollers [p. 30–31].
2. **Software components:** cross toolchain, bootloader, Linux kernel, C library, libraries and applications [p. 39]. Bootloader + kernel with drivers for one board = a **BSP** [p. 40].
3. The **C library** is the interface between applications and the kernel. It lives in the toolchain (to build) **and** in the root filesystem (to run dynamic programs).
4. **Host** = the development PC, **target** = the embedded system. They are linked by a **serial line** (always), often a network, sometimes JTAG [p. 45].
5. The SoC's **ROM code** runs first. External RAM is not initialised yet, so it can only load a small first-stage bootloader into **internal SRAM**. That forces a **two-stage boot**: first stage (SRAM, initialises DDR) → second stage (DDR) [p. 98, 101].
6. **Generic chain:** ROM code → first stage → (trusted firmware on many ARMv8 SoCs) → U-Boot → kernel + device tree → init (PID 1). x86 uses BIOS/UEFI + GRUB instead [p. 90–94, 117].
7. Embedded hardware is not discoverable, so the bootloader passes a **device tree** (x86 uses **ACPI** tables) [p. 211]. The kernel command line (`console=`, `root=`) is set in U-Boot's `bootargs` [p. 152, 214].
8. The kernel mounts the root filesystem given by `root=` (or an **initramfs**), then runs `init=`, `/sbin/init`, `/etc/init`, `/bin/init` or `/bin/sh`. Nothing found → **kernel panic** [p. 223, 243].

## Learning objectives

At the end of this section you can, **without notes**:

1. Define embedded Linux, name the architectures it runs on, and say when it is the wrong choice.
2. Name the software components of an embedded Linux system and what each produces.
3. Explain *why* embedded boots are two-stage, using ROM, SRAM and DDR.
4. Draw the generic embedded boot chain, compare it with x86 (BIOS/UEFI), and apply it to one real SoC (BBB).
5. Explain what the device tree and the kernel command line are for.
6. Open a serial console on a board and stop in U-Boot.

## Session plan

| Time | Activity | Output |
| --- | --- | --- |
| 0:00–0:25 | Read parts 1 to 5, redraw each diagram **by hand** | 5 hand-drawn diagrams |
| 0:25–0:40 | Questions in part 6, on paper | 20 written answers |
| 0:40–1:10 | Practice in part 7 (PC, then the board) | Notes + saved boot log |
| 1:10–1:15 | Check with the answer key, update `progress.md` | Score out of 20 |

---

## 1. What "embedded Linux" means

An **embedded system** is a computer built into a product to do one job: a router, a video system, a bike computer, a robot, even rockets and satellites [p. 24–28]. The user does not see it as "a computer".

**Embedded Linux** is the usage of the Linux kernel and various open-source components in embedded systems [p. 21]. What changes compared with your PC:

| | Your PC | Typical embedded Linux system |
| --- | --- | --- |
| CPU | x86-64 | ARM, RISC-V, PowerPC, MIPS, sometimes x86 |
| How software is built | Natively, on the machine | **Cross-compiled** on a host PC |
| Who assembles the system | A distribution (Ubuntu…) | **You**, or Buildroot/Yocto |
| Firmware / boot | BIOS or UEFI + GRUB | SoC **ROM code** + **U-Boot** (or similar) |
| Hardware discovery | ACPI, PCI (automatic) | **Device tree** (described by hand) |
| Interface | Screen, keyboard | **Serial console**, network |
| Resources | GBs of RAM, big disk | From a few MB to a few GB |

### Why Linux in a product? [p. 22]
Reuse of existing components (protocols, drivers), no per-unit royalties, full control over updates (no vendor lock-in), quality foundations, security (you can audit all sources), community support.

### What hardware can run it? [p. 30–33]
- **Architectures:** x86/x86-64, ARM (hundreds of SoCs), RISC-V, PowerPC, MIPS, FPGA soft cores (Microblaze, Nios II), and others.
- **MMU:** both MMU and no-MMU CPUs are supported; no-MMU has limitations. **Small 8/16-bit microcontrollers are not supported.**
- **RAM:** a very basic system works in 8 MB; a realistic one needs at least 32 MB. **Storage:** from 4 MB; block storage (SD/eMMC, USB, SATA) or raw NAND/NOR flash.
- **Buses and networking:** I2C, SPI, 1-wire, SDIO, PCI, USB, CAN; Ethernet, Wi-Fi, Bluetooth, IPv4/IPv6.
- Only the **toolchain, bootloader and kernel** are architecture-dependent; the rest is generally architecture-independent.

### Types of hardware platforms [p. 34–36]
Vendor **evaluation boards** (expensive, many peripherals, for development), **System on Module** (CPU+RAM+flash on a small board, for small/medium products), **community boards** (BeagleBone, Raspberry Pi: cheap, fewer peripherals), **custom boards**. Choose a SoC whose support is in the **mainline** kernel and bootloader: it saves a lot of time and cost.

**When Linux is the wrong choice** (general engineering knowledge, not from the slides): microamp power budgets, hard real-time in microseconds, instant boot, or tiny MCUs. Use an RTOS (Zephyr, FreeRTOS) on a microcontroller instead.

## 2. The software components

Every later section of the module builds one of these.

```mermaid
flowchart LR
  subgraph HOST["Host PC (x86-64): where you build"]
    TC["1 · Cross toolchain<br/>gcc, binutils, C library, kernel headers"]
  end
  subgraph TARGET["Target board: where it runs"]
    BL["2 · Bootloader<br/>e.g. U-Boot (SPL + main)"]
    K["3 · Kernel<br/>kernel image + board .dtb"]
    RFS["4 · Root filesystem<br/>init, C library, libraries, apps"]
  end
  TC -- compiles --> BL
  TC -- compiles --> K
  TC -- compiles + provides libc --> RFS
  BL -- loads and starts --> K
  K -- mounts, runs init --> RFS
```

| # | Component | Role [p. 39] | Module |
| --- | --- | --- | --- |
| 1 | Cross toolchain | Compiler that runs on the host but generates code for the target | T1, T2 |
| 2 | Bootloader | Started by the hardware: basic init, loads and runs the kernel. Disappears once the kernel runs [p. 38] | (needed for demo) |
| 3 | Kernel + device tree | Process and memory management, network stack, drivers; offers services (system calls) to user space | T3 |
| 4 | Root filesystem | C library (the interface between apps and the kernel), libraries, applications, init | T4, T5 |

Key ideas:

- **Three kinds of work** [p. 40]: **BSP** development (bootloader + kernel + drivers for a board), **system integration** (assembling everything into a working system: this course), **application** development.
- The **C library** lives in **two places**: in the toolchain (to compile and link) and in the rootfs (to run dynamically linked programs).
- The toolchain's **kernel headers** define which syscalls user space knows. Safe rule: **same or older** than the kernel that runs on the board (details in Section 2).
- The **device tree** exists because embedded hardware cannot be discovered. The `.dts` source is compiled to a `.dtb` that the bootloader hands to the kernel.
- **Buildroot and Yocto** build all of this automatically and output a bootable image.

### Host and target [p. 38, 45–46]

```
   HOST (development PC)                         TARGET (embedded system)
   x86-64, full Linux desktop                    ARM / RISC-V / ... , minimal Linux
   ┌───────────────────────┐   serial line   ┌────────────────────────────┐
   │ cross toolchain       │◄───────────────►│ applications + libraries   │
   │ debugger              │   (always)      │ C library                  │
   │ serial terminal       │   network       │ Linux kernel               │
   │ (picocom, minicom…)   │◄───────────────►│ bootloader (gone after     │
   └───────────────────────┘   JTAG (rare)   │  starting the kernel)      │
                                             └────────────────────────────┘
```

Serial terminal: `picocom -b 115200 /dev/ttyUSB0`, quit with Ctrl-A then Ctrl-X [p. 46]. `ttyUSBx` = USB-serial adapter, `ttySx` = real serial port.

### How your `hello` becomes something the target can run

```mermaid
flowchart LR
  SRC["hello.c"] --> CPP["preprocessor<br/>(sysroot headers)"]
  CPP --> CC["compiler cc1<br/>(target CPU options)"]
  CC --> AS["assembler as<br/>→ hello.o (target code)"]
  AS --> LD["linker ld<br/>+ C library"]
  LD --> ELF["hello<br/>ELF for the target"]
  ELF -->|copy to rootfs| BOARD["runs on the board"]
  ELF -->|qemu-user| QEMU["runs on PC via emulation"]
  ELF -.->|./hello on x86| ERR["Exec format error"]
```

> **🔧 On your BBB:** toolchain `arm-training-linux-musleabihf` (GCC 15.2, musl, Linux 6.6 headers, cortex-a8, VFPv3, hard float, in `~/x-tools/`). Bootloader = `MLO` + `u-boot.img`. Kernel = `zImage` + `am335x-boneblack.dtb`.

## 3. Inside a SoC

A **SoC** (System on Chip) = CPU core(s) + on-chip devices on one chip [p. 30]. For booting, the parts that matter are [p. 101]:

```
  ┌──────────────────────── SoC ─────────────────────────┐
  │  CPU core(s)    ROM code (read-only, from the vendor) │
  │  SRAM (small, works at power-on)                      │      ┌──────────────┐
  │  DDR controller ──────────────────────────────────────┼─────►│ DDR memory   │ big, but DEAD
  │  MMC controller ──► eMMC / SD    other peripherals    │      │ (outside)    │ until initialised
  └───────────────────────────────────────────────────────┘      └──────────────┘
```

> **🔧 On your BBB:**
> - **SoC:** TI **AM3358** (AM335x). One ARM **Cortex-A8** at 1 GHz, ARMv7-A, **VFPv3** FPU + NEON. This is why your toolchain targets `cortex-a8`, `vfpv3`, hard float.
> - **RAM:** 512 MB **DDR3**, outside the SoC. **Storage:** 4 GB **eMMC** on the board (rev C) + **microSD** slot.
> - **Serial console:** header **J1**, 6 pins, next to the Ethernet port. 3.3 V, **115200 8N1**.
> - **Boot button S2** (near the microSD slot): held at power-on, the SoC tries **microSD before eMMC**.

### Serial wiring on the BBB (J1)

```
   BBB header J1 (pin 1 has a white dot, nearest the Ethernet jack)
   ┌───┬───┬───┬───┬───┬───┐
   │ 1 │ 2 │ 3 │ 4 │ 5 │ 6 │
   │GND│ - │ - │RX │TX │ - │
   └─┬─┴───┴───┴─┬─┴─┬─┴───┘
     │           │   │
     │           │   └──────► cable RX   (board TX → your RX)
     │           └──────────◄ cable TX   (your TX → board RX)
     └────────────────────── cable GND
   Cable VCC: leave UNCONNECTED.  Cable must be 3.3 V, never 5 V.
```

General rule for any board: **cross TX and RX, share GND, match the voltage** (most SoCs use 3.3 V or 1.8 V, never 5 V), and match the baud rate (115200 is the usual default).

## 4. Memory: why the boot needs two stages

This is the single most important idea of section 0. It is true for most embedded SoCs [p. 98].

- The **ROM code** is written by the SoC vendor, built into the chip, and **cannot be changed**. Its behaviour is in the datasheet.
- It runs with **external RAM not initialised**, so it can only load the bootloader into the small **internal SRAM**.
- That limits the bootloader's size and forces **two steps**: a **first stage** (small, runs from SRAM, **initialises the DDR**) and a **second stage** (larger, runs from DDR).

```mermaid
flowchart TB
  subgraph SOC["Inside the SoC"]
    ROM["ROM code<br/>read-only, from the vendor"]
    SRAM["Internal SRAM<br/>small (tens to hundreds of KB)"]
  end
  subgraph BOARD["On the board, outside the chip"]
    DDR["DDR memory<br/>big, DEAD until the first stage initialises it"]
  end
  ROM -->|"step 1: loads first stage, runs it"| SRAM
  SRAM -->|"step 2: first stage configures the DDR controller"| DDR
  SRAM -->|"step 3: loads second stage into DDR, runs it"| DDR
```

In U-Boot, the first stage is called the **SPL** (Secondary Program Loader): a stripped-down U-Boot, small enough for SRAM, with **no shell**, its behaviour hard-coded. Some platforms add a **TPL** (Tertiary Program Loader) before it: TPL → SPL → U-Boot [p. 132].

Not every SoC follows this exactly. On **NXP i.MX6**, the image carries a header with DDR settings, so the ROM code can initialise DDR itself and load U-Boot directly [p. 121].

> **🔧 On your BBB (AM335x):**
> ```
>  Address           Region                 Usable at power-on?   Who uses it
>  0x4000_0000 ...   Boot ROM               yes (read-only)       ROM code
>  0x402F_0400 ...   Internal SRAM (~100KB) yes                   SPL / MLO
>  0x8000_0000 ...   DDR3 512 MB            NO, needs init        U-Boot, kernel, Linux
>  0x9FFF_FFFF       end of DDR
> ```
> Inside DDR, U-Boot uses load addresses from its environment (`loadaddr`, `fdtaddr`, `rdaddr`). Typical AM335x defaults are around `0x8200_0000` (kernel) and `0x8800_0000` (device tree), but **check them yourself** with `printenv` in practice 7.2.

**ROM recovery** [p. 102]: most ROM codes can also receive a bootloader over **UART or USB** to rescue a board with a missing or broken bootloader (vendor tools: STM32CubeProgrammer, NXP `uuu`, SAM-BA, `sunxi-fel`; vendor-agnostic: Bootlin's **Snagboot**).

## 5. The boot chain

### 5.1 What a bootloader does [p. 88]
Basic hardware init → **load** a binary (usually the kernel) from flash, network or other storage → possibly **decompress** it → **execute** it. Most bootloaders also give a **shell or menu**. It is the first code on the CPU that *you* can modify.

### 5.2 On x86 PCs [p. 90–95]

| | Legacy BIOS (before ~2005–2006) | UEFI (since ~2005–2006) |
| --- | --- | --- |
| Firmware | BIOS, in flash, closed, initialises RAM | UEFI firmware, in flash, also offers runtime services |
| Where the bootloader is | **MBR** (sector 0): 446 bytes of stage 1 + partition table; stage 2 at a fixed offset | A file in the **EFI System Partition** (FAT): `/efi/boot/bootx64.efi` |
| Bootloader | GRUB (stage 1 → stage 2) | GRUB, systemd-boot, shim (secure boot), or the kernel itself (EFI stub) |
| Hardware description | **ACPI** tables from the firmware | **ACPI** tables |

UEFI and ACPI also exist on ARM servers (ARM SystemReady), but are **not common on embedded ARM** [p. 96].

### 5.3 Bootloaders you will meet [p. 104–109]
**GRUB** (x86 standard), **Syslinux** (FAT, PXE, CD), **systemd-boot** and **shim** (UEFI), **U-Boot** (the de-facto standard on embedded: ARM, ARM64, RISC-V, PowerPC, MIPS; very likely the one your vendor ships), **Barebox** (cleaner alternative, less used).

### 5.4 Trusted firmware on modern SoCs [p. 111–118]
Many modern SoCs also run a **secure firmware that stays resident** after Linux starts, in memory Linux cannot access.
- **ARM** has 4 exception levels: **EL3** secure firmware, **EL2** hypervisor, **EL1** Linux kernel, **EL0** user space; and 2 worlds: **normal** (Linux) and **secure** (TrustZone).
- Linux calls the secure firmware through standard interfaces: **PSCI** (CPU on/off, idle, reset) and **SCMI** (clocks, power domains, sensors). This firmware is **mandatory on ARMv8** and on some ARMv7 SoCs.
- **TF-A** (Trusted Firmware-A) is the reference implementation (secure monitor at EL3). **OP-TEE** is the common open-source trusted OS (TEE) in the secure world.
- ARM naming: **BL1** ROM code → **BL2** first stage → **BL31** secure monitor → **BL32** TEE (optional) → **BL33** second-stage bootloader (U-Boot) → Linux.
- **RISC-V** equivalent: M-mode firmware **OpenSBI** (stays resident, SBI calls), kernel in S-mode, apps in U-mode.

### 5.5 The generic embedded chain (plain text: redraw this by hand)

```
 Stage                 Stored in                         Runs from    Does                                  Loads next
 ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 [1] ROM code (BL1)    inside the SoC                    ROM          reads boot pins, finds 1st stage      1st stage → SRAM
 [2] 1st stage (BL2)   flash/SD/eMMC, known location     SRAM         clocks, DDR init, pin mux             2nd stage → DDR
     (U-Boot SPL, TF-A BL2…)
 [ ] secure fw (BL31)  (optional, ARMv8 / some ARMv7)    DDR/SRAM     stays resident, PSCI/SCMI services    —
 [3] 2nd stage (BL33)  flash/SD/eMMC                     DDR          env, storage, network, shell          kernel + .dtb → DDR
     (U-Boot)
 [4] Kernel            storage, or network (TFTP)        DDR          drivers from DT, mounts root=         init
 [5] init (PID 1)      root filesystem                   DDR (user)   starts services, shell, apps          everything else
```

### 5.6 Real examples on ARM [p. 120–124]

| SoC | Boot flow | Where the first stage is |
| --- | --- | --- |
| **TI AM335x** (BeagleBone Black), ARMv7 | ROM → U-Boot SPL (SRAM) → U-Boot → Linux | file `MLO` in the first bootable FAT partition; then `u-boot.img` |
| **NXP i.MX6**, ARMv7 | ROM → U-Boot → Linux (SPL flow also possible) | raw, 1 KB offset on the SD card (`u-boot.imx`, header with DDR settings) |
| **STM32MP1**, ARMv7 | ROM → TF-A BL2 (SRAM) → U-Boot (BL33) + TF-A secure services (BL32) → Linux | GPT partitions `fsbl1`/`fsbl2`, then `fip` |
| **NXP i.MX93**, ARMv8 | ROM → U-Boot SPL (+ DDR firmware) → TF-A BL31 → U-Boot → Linux | fixed location (SD: 0x8000) |
| **TI AM62x** (BeaglePlay) | several cores: R5 SPL, TI security firmware, TF-A, optional OP-TEE, A53 SPL → U-Boot → Linux | `tiboot3.bin`, `tispl.bin`, `u-boot.img` on a FAT `boot` partition |

**Lesson:** the *idea* (ROM → small first stage → DDR → bootloader → kernel) is the same everywhere. The *files, partitions and extra firmware* are SoC-specific: always read the SoC datasheet and the U-Boot board doc.

### 5.7 The same chain over time (BBB example)

```mermaid
sequenceDiagram
  autonumber
  participant ROM as ROM code (in SoC)
  participant SPL as SPL / MLO (SRAM)
  participant UB as U-Boot (DDR)
  participant K as Kernel (DDR)
  participant I as init PID 1
  Note over ROM: power on, read SYSBOOT pins
  ROM->>ROM: try boot devices in order (eMMC, SD, UART, USB)
  ROM->>SPL: copy MLO to SRAM 0x402F0400, jump
  SPL->>SPL: init clocks + DDR3
  SPL->>UB: copy u-boot.img to DDR, jump
  UB->>UB: countdown (press key = U-Boot prompt)
  UB->>UB: run bootcmd: load zImage + .dtb, set bootargs
  UB->>K: bootz kernel - dtb
  K->>K: decompress, parse device tree, probe drivers
  K->>K: mount root= filesystem (or initramfs)
  K->>I: exec /sbin/init
  I->>I: /etc/inittab → rcS → shell or getty on ttyS0
```

> **🔧 On your BBB: [1] ROM code.** Reads the **SYSBOOT** pins to choose the device order:
>
> ```mermaid
> flowchart LR
>   P([Power on]) --> Q{S2 held?}
>   Q -- no --> A1[eMMC MMC1] --> A2[microSD MMC0] --> A3[UART0] --> A4[USB0]
>   Q -- yes --> B1[SPI0] --> B2[microSD MMC0] --> B3[USB0] --> B4[UART0]
> ```
>
> On each device it looks for MLO: a file named **`MLO`** on the **first FAT partition, marked active**, or at fixed raw offsets. First device with a valid MLO wins. `MLO` = SPL + an 8-byte header (image size, load address) that the ROM code reads.

### 5.8 U-Boot: from countdown to kernel [p. 152, 213]
U-Boot has a **command line** (press a key during the countdown), an **environment** of variables, and drivers for MMC, Ethernet/TFTP, USB, FAT and ext4.
- `bootcmd` = commands run automatically after the countdown. `bootargs` = the kernel command line.
- Boot commands: **`bootz`** (ARM32 `zImage`), **`booti`** (ARM64 / RISC-V `Image`), **`bootm`** (legacy U-Boot image / FIT), **`zboot`** (x86 `bzImage`).
- `bootz <kernel addr> <initrd addr or -> <dtb addr>`. The `-` means no initramfs.

The typical sequence, in essence (BBB values):
```
load mmc 0:1 ${loadaddr} zImage                 # 1. kernel → DDR at address X
load mmc 0:1 ${fdtaddr}  am335x-boneblack.dtb   # 2. device tree → DDR at address Y
setenv bootargs console=ttyS0,115200n8 root=/dev/mmcblk0p2 rw rootwait
bootz ${loadaddr} - ${fdtaddr}                  # 3. start the kernel: bootz X - Y
```

### 5.9 The kernel [p. 168–170, 211, 214]
- **Roles:** manage CPU, memory and I/O; offer portable APIs to user space; share hardware between applications.
- **System calls** (about 400) are the main interface to user space. Applications normally call the **C library**, which makes the syscall.
- **Hardware description:** non-discoverable hardware (serial, Ethernet, I2C, NAND, USB controllers…) is described by the **device tree** on most embedded devices, by **ACPI** on x86.
- **Command line:** changes kernel behaviour without recompiling. `console=` = where kernel messages go, `root=` = the root filesystem. Example: `console=ttyS0 root=/dev/mmcblk0p2 rootwait`.

Boot steps: the compressed image decompresses itself, sets up the MMU, reads the device tree and probes drivers, mounts the root filesystem, runs init.

### 5.10 Root filesystem and init [p. 223–245]
- The **root filesystem** is mounted **by the kernel** itself, from `root=` (`mount` is a program, so it cannot exist before a filesystem is mounted). It can come from a disk or SD partition, NAND flash, the **network (NFS)**, or **memory**.
- No usable root filesystem → `Kernel panic - not syncing: VFS: Unable to mount root fs`.
- **initramfs** = a compressed CPIO archive (built into the kernel or loaded by the bootloader) extracted into RAM. Used for very fast boot of small systems, or as an **intermediate step** that loads drivers then switches to the real root (`switch_root`). Desktop distributions always use one.
- **init:** the kernel runs `init=` if given, else tries **`/sbin/init`, `/etc/init`, `/bin/init`, `/bin/sh`**. With an initramfs it looks only for **`/init`** (or `rdinit=`). Nothing works → **kernel panic**. init starts every other program and adopts orphaned processes; it must never exit.
- Small systems use **BusyBox init** (`/etc/inittab` → `/etc/init.d/rcS` → shell/getty); bigger ones **systemd**.

### 5.11 What the SD card you will build looks like (BBB)

```
 microSD card
 ┌──────────┬─────────────────────────────────┬──────────────────────────────────────┐
 │ MBR      │ Partition 1: FAT32, boot flag   │ Partition 2: ext4                     │
 │ (part.   │  MLO          (SPL)             │  /sbin/init  /bin  /lib  /etc  /dev   │
 │  table)  │  u-boot.img   (U-Boot)          │  /usr  ...   your application         │
 │          │  zImage       (kernel)          │                                       │
 │          │  am335x-boneblack.dtb           │  = the root filesystem (root=…p2)     │
 └──────────┴─────────────────────────────────┴──────────────────────────────────────┘
   read by:     ROM → MLO,  SPL → u-boot.img,     read by: the kernel (mount)
                U-Boot → zImage + dtb
```

### Compare with your PC

| Job | x86 PC | Generic embedded ARM | BeagleBone Black |
| --- | --- | --- | --- |
| First code, hardware + RAM init | BIOS / UEFI firmware | ROM code + first stage | ROM code + SPL (`MLO`) |
| Secure firmware | (in UEFI) | TF-A / OP-TEE (often) | none |
| Load the kernel, pass parameters | GRUB / systemd-boot | U-Boot (BL33) | U-Boot |
| Describe the hardware | ACPI tables | Device tree `.dtb` | `am335x-boneblack.dtb` |
| Kernel | Linux x86-64 | Linux, same source | Linux ARM32 (`zImage`) |
| First user process | systemd | BusyBox init or systemd | BusyBox init (in the labs) |

### Common mistakes (read twice)

| Mistake | What you see | Fix |
| --- | --- | --- |
| RX/TX not crossed | Nothing on the console | Swap the two data wires |
| Wrong baud rate | Garbage characters | 115200 8N1 (check the board doc) |
| Not in the `dialout` group | `Permission denied` on `/dev/ttyUSB0` | `usermod -aG dialout`, log out/in |
| Fresh SD card ignored (BBB) | Old system boots | Hold **S2** at power-on |
| First stage on the wrong partition/offset | Board silent after power-on | Follow the SoC's rule (BBB: first partition FAT, boot flag set) |
| `console=` wrong in bootargs | Bootloader output, then silence after "Starting kernel" | Right UART name + speed (BBB: `console=ttyS0,115200n8`) |
| No `rootwait` with an SD rootfs | Panic: "VFS: Unable to mount root fs" | Add `rootwait` |
| Dynamic binary on an empty rootfs | `not found` though the file exists | Link statically, or add the libc + loader |

---

## 6. Questions — answer by hand, on paper

Write full sentences. **Questions 1 to 10 without looking back at the lesson.**

**Concepts**
1. Give three differences between a Linux PC and an embedded Linux system.
2. What is cross-compilation? Name the *host* and the *target* in your setup.
3. List the software components of an embedded Linux system and one sentence on the role of each. What is a BSP?
4. Why is the C library part of both the toolchain and the root filesystem?
5. Which processors can Linux not run on, and how much RAM does a realistic system need? When would you choose a microcontroller with an RTOS instead? Give one product example.

**Boot chain**
6. Draw the generic embedded boot chain from power-on to the shell. For each stage write: where it is stored, where it runs (ROM, SRAM or DDR), and what it loads next. Then add the BBB file names.
7. Why can't the ROM code load the full bootloader directly into DDR on most SoCs? What does the first stage (e.g. U-Boot SPL) solve? Name one SoC where the ROM does it differently.
8. What is the file `MLO` on the BBB, and where must it be on a microSD card for the ROM to find it?
9. You power the BBB with a fresh microSD card inserted, but it boots the old system from the eMMC. Why, and what do you do?
10. What two things does U-Boot need to load into RAM to boot a modern ARM kernel, and which command starts it on ARM32? On ARM64?

**Kernel and user space**
11. What is the device tree, and why do embedded boards need one while PCs don't?
12. What is `bootargs`? Explain each part of `console=ttyS0,115200n8 root=/dev/mmcblk0p2 rw rootwait`.
13. In what order does the kernel look for init? What happens if none is found, or if init exits?
14. What is an initramfs, and give its two main uses.
15. Map each PC boot stage (BIOS/UEFI, GRUB, kernel, systemd) to its embedded equivalent.

**Going further**
16. What is trusted firmware (TF-A, OP-TEE)? Why does it stay in memory after Linux starts, and on which ARM processors is it mandatory?
17. Name the four ARM exception levels and what runs at each.
18. What is the ROM code recovery mechanism used for? Name one tool.
19. Serial console: which BBB J1 pins do you connect, what voltage, which speed? What can happen with a 5 V cable?
20. Where in the boot chain will your custom syscall (Task 3) live, and which components will Buildroot and Yocto (Tasks 4 and 5) build?

**Bonus (diagnosis, no answer in the lesson: reason it out)**
21. The console shows `U-Boot SPL 2024.04 …` and then nothing. Which stage failed, and name two possible causes.
22. The console shows `Starting kernel ...` and then nothing. Name the two most likely causes.

---

## 7. Hands-on practice — no AI

For each step, write in your notebook: **the command, what it showed, and why.** If something fails, read the error, use `man`, the Bootlin slides or official docs.

### 7.1 On your PC (15 min)

**a. Your own boot chain.**
```bash
cat /proc/cmdline          # kernel command line from your bootloader
ps -p 1 -o pid,comm        # who is PID 1?
ls /boot                   # kernel, initramfs; any .dtb? (why not, on x86?)
ls /sys/firmware/efi 2>/dev/null && echo UEFI || echo "legacy BIOS"
dmesg | head -30           # first kernel messages
```
→ Fill this table in your notebook:

| Stage | On my PC (name it) | On the BBB |
| --- | --- | --- |
| Firmware (BIOS or UEFI?) | | ROM + SPL |
| Bootloader | | U-Boot |
| Kernel version | | |
| Root device (`root=`) | | |
| Initramfs used? | | |
| PID 1 | | |

**b. Your cross toolchain.**
```bash
export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH
ls $HOME/x-tools/arm-training-linux-musleabihf/bin/
arm-training-linux-musleabihf-gcc -v          # find --with-cpu, --with-float, --with-fpu
arm-training-linux-musleabihf-gcc -print-sysroot
```
→ In the sysroot, find the kernel headers version (`usr/include/linux/version.h`) and the C library files.

**c. Your ARM binary.**
```bash
cd ~/development/embedded-linux-bbb-labs/toolchain
file hello
readelf -h hello | grep -E 'Class|Machine|Entry'
readelf -A hello                     # CPU name and FP ABI
./hello                              # on x86: what happens, and why?
```

**d. The bootloader images.**
```bash
cd ~/development/embedded-linux-bbb-labs/bootloader/data
ls -l MLO u-boot.img
hexdump -C MLO | head -2
hexdump -C u-boot.img | head -2
```
→ MLO bytes 0–3, little-endian: compare with the file size. Bytes 4–7: the load address. **Place it on the memory map of part 4.** SRAM or DDR?
→ `u-boot.img` first 4 bytes: `27 05 19 56` = legacy U-Boot image, `d0 0d fe ed` = FIT image. Which one? Confirm with `mkimage -l u-boot.img` (package `u-boot-tools`).

### 7.2 On the BeagleBone Black (15 min, needs a 3.3 V USB-serial cable)

**a. Serial console.** Board unpowered. Wire as in the J1 diagram of part 3.
```bash
sudo usermod -aG dialout $USER     # then log out/in once
picocom -b 115200 --logfile boot.log /dev/ttyUSB0     # quit: Ctrl-A then Ctrl-X
```

**b. Watch a full boot.** Power the board. Then, in `boot.log`, mark each stage and fill in:

| Stage | First line in the log that proves it | Time (s) if shown |
| --- | --- | --- |
| SPL | | |
| U-Boot | | |
| Kernel starts | | |
| Root filesystem mounted | | |
| init runs | | |

**c. Stop in U-Boot.** Reboot, press a key during the countdown, then:
```
version
bdinfo
printenv bootcmd
printenv bootargs
printenv loadaddr fdtaddr
mmc list
mmc dev 0
mmc part
fatls mmc 0:1        # only with a microSD that has a FAT partition
```
→ Write `loadaddr` and `fdtaddr` on your memory map. Are they in DDR?
→ Read `bootcmd` and explain it step by step in your own words. (It may call other variables: `printenv` those too.)
→ `boot` to continue.

**d. The S2 button.** Power off, hold S2, power on, release after 3 s. Does the log change? Which device did the SPL boot from?

**Safety:** do **not** run anything that writes to the eMMC in this section (`mmc write`, `saveenv`, `fastboot`, `dd` on `mmcblk1`).

### 7.3 No board or serial cable yet?
Order a cable (3.3 V, FTDI or CP2102 chip). Meanwhile read slides pp. 86–124 ("Bootloaders and firmware") of `embedded-linux-slides.pdf`, then redraw the generic boot chain, the BBB memory map and the STM32MP1 flow from memory.

---

## 8. Self-check and scoring

Score each objective honestly, then copy the scores into `progress.md`.

| Level | Meaning |
| --- | --- |
| 0 | I can't do it |
| 1 | I can do it with my notes open |
| 2 | I can do it without notes |
| 3 | I can explain it to someone else and answer their "why" |

| Objective | Score (0–3) |
| --- | --- |
| Define embedded Linux, its hardware range, and when not to use it | |
| Name the software components and their outputs | |
| Explain the two-stage boot (ROM, SRAM, DDR) | |
| Draw the generic boot chain, compare with x86, apply to the BBB | |
| Device tree and kernel command line | |
| Serial console + stop in U-Boot | |

**Pass mark for moving to section 1:** questions ≥ 16/20, every objective ≥ 2. Anything at 0 or 1 goes in the "To redo" column of `progress.md`.
