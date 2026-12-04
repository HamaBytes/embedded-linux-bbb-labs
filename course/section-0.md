# Section 0 — What embedded Linux is, and how the BeagleBone Black boots

**Time:** 75 minutes. **Rule:** no AI, no copy-paste of answers. Pen and paper for the questions, your own hands on the keyboard for the practice.
**Answer key:** `section-0-answers.md`. Open it only after you have written every answer.
**Progress tracker:** `progress.md`. Update it at the end of the session.

> **Diagrams:** they are written in Mermaid. They render in VS Code (Markdown Preview Mermaid Support extension), on GitHub/GitLab, or at mermaid.live (offline: paste into any Mermaid viewer). The most important ones also have a plain-text version.

## Learning objectives

At the end of this section you can, **without notes**:

1. Define embedded Linux and say when it is the wrong choice.
2. Name the 4 components of an embedded Linux system and what each produces.
3. Draw the 5-stage BBB boot chain, with **where each stage is stored** and **where it runs** (ROM, SRAM, DDR).
4. Explain *why* the SPL exists, using the SRAM/DDR memory map.
5. Read a kernel command line and say what each argument does.
6. Open a serial console on the BBB and stop in U-Boot.

## Session plan

| Time | Activity | Output |
| --- | --- | --- |
| 0:00–0:25 | Read parts 1 to 5, redraw each diagram **by hand** | 5 hand-drawn diagrams |
| 0:25–0:40 | Questions in part 6, on paper | 20 written answers |
| 0:40–1:10 | Practice in part 7 (PC, then the board) | Notes + saved boot log |
| 1:10–1:15 | Check with the answer key, update `progress.md` | Score out of 20 |

---

## 1. What "embedded Linux" means

An **embedded system** is a computer built into a product to do one job: a router, a car dashboard, a smart meter, a 3D printer. The user does not see it as "a computer".

**Embedded Linux** is the same Linux kernel as on your PC, plus a minimal user space, on that kind of hardware. What changes:

| | Your PC | Embedded Linux (BBB) |
| --- | --- | --- |
| CPU | x86-64 | ARM Cortex-A8 (ARMv7-A, 32-bit) |
| How software is built | Natively, on the machine | **Cross-compiled** on a host PC |
| Who assembles the system | A distribution (Ubuntu…) | **You**, or Buildroot/Yocto |
| Firmware / boot | UEFI + GRUB | SoC boot ROM + **U-Boot** |
| Hardware discovery | ACPI, PCI (automatic) | **Device tree** (described by hand) |
| Interface | Screen, keyboard | **Serial console**, network |
| Resources | GBs of RAM, big disk | 512 MB RAM, 4 GB eMMC |

**When Linux is the wrong choice:** if the device needs microamp power, hard real-time (microseconds), instant boot, or has no MMU and only KB of RAM, use a microcontroller with an RTOS (Zephyr, FreeRTOS). Linux needs an MMU, tens of MB of RAM, and boots in seconds.

## 2. The four components

Every later section of the module builds one of these.

```mermaid
flowchart LR
  subgraph HOST["Host PC (x86-64): where you build"]
    TC["1 · Cross toolchain<br/>gcc, ld, musl, kernel headers"]
  end
  subgraph TARGET["Target BBB (ARM): where it runs"]
    BL["2 · Bootloader<br/>MLO + u-boot.img"]
    K["3 · Kernel<br/>zImage + am335x-boneblack.dtb"]
    RFS["4 · Root filesystem<br/>/sbin/init, /bin, /lib, /etc, your app"]
  end
  TC -- compiles --> BL
  TC -- compiles --> K
  TC -- compiles + provides libc --> RFS
  BL -- loads and starts --> K
  K -- mounts, runs init --> RFS
```

| # | Component | What it produces | Role | Module |
| --- | --- | --- | --- | --- |
| 1 | Cross toolchain | `arm-…-gcc`, sysroot | Turns C into ARM machine code | T1, T2 |
| 2 | Bootloader | `MLO`, `u-boot.img` | Inits clocks + DDR, loads kernel + DT, starts kernel | (needed for demo) |
| 3 | Kernel + device tree | `zImage`, `.dtb` | Manages CPU, memory, processes, drivers, files; offers syscalls | T3 |
| 4 | Root filesystem | a directory tree / image | `init`, shell, libraries, configs, apps | T4, T5 |

Key ideas:

- The **C library** lives in **two places**: in the toolchain (to compile and link) and in the rootfs (to run dynamically linked programs). Your toolchain uses **musl**.
- The toolchain's **kernel headers** (yours: Linux 6.6) define which syscalls user space knows. They must be the **same or older** than the kernel that runs on the board.
- The **device tree** exists because ARM boards cannot discover their hardware. The `.dts` source is compiled to a `.dtb` that the bootloader hands to the kernel.
- **Buildroot and Yocto** build all four automatically and output a bootable image.

### How your `hello` becomes something the BBB can run

```mermaid
flowchart LR
  SRC["hello.c"] --> CPP["preprocessor<br/>(sysroot headers)"]
  CPP --> CC["compiler cc1<br/>-mcpu=cortex-a8 -mfloat-abi=hard"]
  CC --> AS["assembler as<br/>→ hello.o (ARM)"]
  AS --> LD["linker ld<br/>+ musl libc.a (static)"]
  LD --> ELF["hello<br/>ELF 32-bit ARM"]
  ELF -->|copy to rootfs| BBB["runs on BBB"]
  ELF -->|qemu-arm| QEMU["runs on PC via emulation"]
  ELF -.->|./hello on x86| ERR["Exec format error"]
```

## 3. The BeagleBone Black hardware

- **SoC:** TI **AM3358** (Sitara AM335x). One ARM **Cortex-A8** at 1 GHz, ARMv7-A, **VFPv3** floating point + NEON.
- **RAM:** 512 MB **DDR3**, *outside* the SoC. Unusable until the DDR controller is initialised.
- **Storage:** 4 GB **eMMC** soldered on the board (rev C) + **microSD** slot.
- **Serial console:** header **J1**, 6 pins, next to the Ethernet port. 3.3 V, **115200 8N1**.
- **Boot button S2** (near the microSD slot): held at power-on, the SoC tries **microSD before eMMC**.

This is why your toolchain targets `cortex-a8`, `vfpv3`, hard float.

### Serial wiring (J1)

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

## 4. Memory: why the boot needs two stages

This is the single most important picture of section 0. Everything about the SPL follows from it.

```mermaid
flowchart TB
  subgraph SOC["Inside the AM3358 chip"]
    ROM["Boot ROM<br/>0x4000_0000 region<br/>read-only, factory code"]
    SRAM["Internal SRAM<br/>MLO loaded at 0x402F_0400<br/>small: roughly 100 KB usable"]
  end
  subgraph BOARD["On the board, outside the chip"]
    DDR["DDR3, 512 MB<br/>0x8000_0000 → 0x9FFF_FFFF<br/>DEAD until SPL initialises it"]
  end
  ROM -->|"step 1: copies MLO"| SRAM
  SRAM -->|"step 2: SPL inits DDR,<br/>copies u-boot.img"| DDR
```

```
 Address           Region                 Usable at power-on?   Who uses it
 0x4000_0000 ...   Boot ROM               yes (read-only)       ROM code
 0x402F_0400 ...   Internal SRAM (~100KB) yes                   SPL / MLO
 0x8000_0000 ...   DDR3 512 MB            NO, needs init        U-Boot, kernel, Linux
 0x9FFF_FFFF       end of DDR
```

Inside DDR, U-Boot uses fixed load addresses defined in its environment (`loadaddr`, `fdtaddr`, `rdaddr`). Typical AM335x defaults are around `0x8200_0000` for the kernel and `0x8800_0000` for the device tree, but **check them yourself** with `printenv` in practice 7.2. Do not trust a number you have not seen on your board.

## 5. The boot chain, step by step

### The whole chain (plain text: redraw this by hand)

```
 Stage            Stored in               Runs from   Initialises / does              Loads next
 ─────────────────────────────────────────────────────────────────────────────────────────────────
 [1] ROM code     inside AM3358           ROM         reads SYSBOOT pins, finds MLO   MLO → SRAM
 [2] SPL (MLO)    SD/eMMC, FAT part. 1    SRAM        clocks, DDR3, pin mux           u-boot.img → DDR
 [3] U-Boot       SD/eMMC, FAT part. 1    DDR         env, MMC, Ethernet, console     zImage + .dtb → DDR
 [4] Kernel       SD/eMMC or TFTP         DDR         MMU, drivers from DT, rootfs    /sbin/init
 [5] init (PID 1) rootfs                  DDR (user)  services, getty, your app       everything else
```

### The same chain over time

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

### [1] ROM code
Factory code inside the SoC; you cannot change it. It reads the **SYSBOOT** pins to choose the order:

```mermaid
flowchart LR
  P([Power on]) --> Q{S2 held?}
  Q -- no --> A1[eMMC MMC1] --> A2[microSD MMC0] --> A3[UART0] --> A4[USB0]
  Q -- yes --> B1[SPI0] --> B2[microSD MMC0] --> B3[USB0] --> B4[UART0]
```

On each device it looks for MLO: as a file named **`MLO`** on the **first FAT partition, marked active**, or at fixed raw offsets. It copies it into **internal SRAM** and jumps to it. First device with a valid MLO wins.

### [2] SPL, file `MLO`
A cut-down build of U-Boot (same source tree) that fits in SRAM. Job: **init clocks and DDR3**, then load `u-boot.img` into DDR and jump. `MLO` = SPL + an 8-byte header (image size, load address) that the ROM code reads.

### [3] U-Boot
Full bootloader with 512 MB of RAM. It has:
- a **command line** (press a key during the countdown on the serial console),
- an **environment** of variables (`bootcmd`, `bootargs`, `loadaddr`, `fdtaddr`…),
- drivers for MMC, Ethernet/TFTP, USB, FAT and ext4.

When the countdown ends, it runs `bootcmd`. In essence:
```
load mmc 0:1 ${loadaddr} zImage                 # kernel → DDR
load mmc 0:1 ${fdtaddr}  am335x-boneblack.dtb   # device tree → DDR
setenv bootargs console=ttyS0,115200n8 root=/dev/mmcblk0p2 rw rootwait
bootz ${loadaddr} - ${fdtaddr}                  # "-" = no initramfs
```

### [4] Linux kernel
1. `zImage` decompresses itself, sets up the MMU.
2. Reads the **device tree**, probes the matching drivers.
3. Mounts the root filesystem given by **`root=`** (or uses an **initramfs** already in RAM).
4. Executes **`/sbin/init`** (or `init=…`, or `rdinit=…` for an initramfs). No init, or init exits → **kernel panic**.

### [5] init, PID 1
First user process, ancestor of all others. Small systems: **BusyBox init** (`/etc/inittab` → `/etc/init.d/rcS` → shell/getty on `ttyS0`). Bigger ones: **systemd**. Minimal: your own program.

### What the SD card you will build looks like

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

| Job | Your PC | BeagleBone Black |
| --- | --- | --- |
| First code at power-on, hardware + RAM init | UEFI firmware | ROM code + SPL (MLO) |
| Load the kernel, pass its parameters | GRUB | U-Boot |
| Describe the hardware to the kernel | ACPI tables (from UEFI) | Device tree `.dtb` |
| Kernel | Linux (x86-64) | Linux (ARM), same source |
| First user process | systemd | BusyBox init (or systemd) |

### Common mistakes (read twice)

| Mistake | What you see | Fix |
| --- | --- | --- |
| RX/TX not crossed | Nothing on the console | Swap the two data wires |
| Wrong baud rate | Garbage characters | 115200 8N1 |
| Not in the `dialout` group | `Permission denied` on `/dev/ttyUSB0` | `usermod -aG dialout`, log out/in |
| Fresh SD card ignored | Old system boots | Hold **S2** at power-on |
| MLO on a non-FAT or non-active partition | Board silent after power-on | First partition FAT, boot flag set |
| `console=` wrong in bootargs | U-Boot output, then silence after "Starting kernel" | `console=ttyS0,115200n8` |
| No `rootwait` with an SD rootfs | Panic: "VFS: Unable to mount root fs" | Add `rootwait` |
| Dynamic binary on an empty rootfs | `not found` though the file exists | Link statically, or add the libc + loader |

---

## 6. Questions — answer by hand, on paper

Write full sentences. **Questions 1 to 10 without looking back at the lesson.**

**Concepts**
1. Give three differences between a Linux PC and an embedded Linux system.
2. What is cross-compilation? Name the *host* and the *target* in your setup.
3. List the four components of an embedded Linux system and one sentence on the role of each.
4. Why is the C library part of both the toolchain and the root filesystem?
5. When would you choose a microcontroller with an RTOS instead of embedded Linux? Give one concrete product example.

**Boot chain**
6. Draw the BBB boot chain from power-on to the shell. For each stage write: where it is stored, where it runs (ROM, SRAM or DDR), and what it loads next.
7. Why can't the ROM code load U-Boot directly into DDR? What problem does the SPL solve? Use the memory map in your answer.
8. What is the file `MLO`, and where must it be on a microSD card for the ROM to find it?
9. You power the BBB with a fresh microSD card inserted, but it boots the old system from the eMMC. Why, and what do you do?
10. What two things does U-Boot need to load into RAM to boot a modern ARM kernel, and with which command does it start the kernel?

**Kernel and user space**
11. What is the device tree, and why do ARM boards need one while PCs don't?
12. What is `bootargs`? Explain each part of `console=ttyS0,115200n8 root=/dev/mmcblk0p2 rw rootwait`.
13. What happens if the kernel cannot find or run `init`? What if `init` exits?
14. What is PID 1, and name two programs commonly used as init in embedded systems.
15. Map each PC boot stage (UEFI, GRUB, kernel, systemd) to its BBB equivalent.

**Applied to your setup**
16. Your toolchain is `arm-training-linux-musleabihf`. Decode each part of that name.
17. Why did you configure the toolchain for `cortex-a8` with hard float? What would happen if you built for a CPU with features the AM3358 lacks?
18. Your `hello` binary is "statically linked". Why does that make it easier to run on a board with an empty rootfs, or under `qemu-arm`?
19. Serial console: which pins of J1 do you connect, what voltage, which speed? What can happen with a 5 V cable?
20. Where in the boot chain will your custom syscall (Task 3) live, and which components will Buildroot and Yocto (Tasks 4 and 5) build?

**Bonus (diagnosis, no answer in the lesson: reason it out)**
21. The console shows `U-Boot SPL 2024.04 …` and then nothing. Which stage failed, and name two possible causes.
22. The console shows `Starting kernel ...` and then nothing. Name the two most likely causes.

---

## 7. Hands-on practice — no AI

For each step, write in your notebook: **the command, what it showed, and why.** If something fails, read the error, use `man`, the Bootlin slides (`embedded-linux-slides.pdf` in your repo) or official docs.

### 7.1 On your PC (15 min)

**a. Your own boot chain.**
```bash
cat /proc/cmdline          # kernel command line from your bootloader
ps -p 1 -o pid,comm        # who is PID 1?
ls /boot                   # kernel, initramfs; any .dtb? (why not, on x86?)
dmesg | head -30           # first kernel messages
```
→ Fill this table in your notebook:

| Stage | On my PC (name it) | On the BBB |
| --- | --- | --- |
| Firmware | | ROM + SPL |
| Bootloader | | U-Boot |
| Kernel version | | |
| Root device (`root=`) | | |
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

### 7.3 No serial cable yet?
Order one (3.3 V, FTDI or CP2102 chip). Meanwhile read the "Bootloaders" chapter of `embedded-linux-slides.pdf`, then redraw the boot chain and the memory map from memory.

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
| Define embedded Linux, and when not to use it | |
| Name the 4 components and their outputs | |
| Draw the boot chain with storage + SRAM/DDR | |
| Explain why the SPL exists (memory map) | |
| Read a kernel command line | |
| Serial console + stop in U-Boot | |

**Pass mark for moving to section 1:** questions ≥ 16/20, every objective ≥ 2. Anything at 0 or 1 goes in the "To redo" column of `progress.md`.
