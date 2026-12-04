# Section 3 — U-Boot on the BeagleBone Black

| | |
| --- | --- |
| **Module link** | T5 (part 1) · AA1 (describe how an embedded Linux system is built) · AA7 (deploy and test on ARM) |
| **Time** | 120 minutes (the first build and SD card preparation take most of it) |
| **Needs the board?** | Parts 1–6 and practice 8.1–8.2: no. Practice 8.3–8.5 (boot from SD, console, TFTP): yes, plus the 3.3 V serial cable and an Ethernet cable |
| **Rule** | No AI, no copy-paste of answers. Pen and paper for the questions, your own hands on the keyboard for the practice |
| **Answer key** | `S03-uboot-bbb-answers.md`. Open it only after you have written every answer |
| **Progress tracker** | `progress.md`, row 3 |
| **Source** | Bootlin slides `embedded-linux-slides.pdf`, pages 126–166 ("U-Boot"). Page numbers are given as [p. N] |
| **Your toolchain** | crosstool-ng · `arm-training-linux-musleabihf` · GCC 15.2 · musl · Linux 6.6 headers · cortex-a8 · VFPv3 · hard float · in `~/x-tools/` |

## Résumé: the things to remember

1. U-Boot is **one source tree, two programs**: the **SPL** (`MLO`, runs in SRAM, inits DDR) and **full U-Boot** (`u-boot.img`, runs in DDR, has a shell) [p. 132, 134].
2. Build in 3 steps: **defconfig → (optional menuconfig) → make with `CROSS_COMPILE`**. For the BBB the defconfig is `am335x_evm_defconfig` (one file for all AM335x boards) and the device tree is `am335x-boneblack` [p. 128, 131, 134].
3. U-Boot is freestanding: **no libc**. Your musl toolchain only provides the compiler and binutils here.
4. The SD card needs a **FAT partition with the boot flag** holding `MLO`, `u-boot.img` (then `zImage`, `.dtb`). Updating U-Boot on external storage = copy the files [p. 135].
5. **Environment** = key/value variables in RAM (`bootcmd`, `bootargs`, `ipaddr`, `serverip`…). `setenv` changes RAM only, `saveenv` persists it [p. 139–141]. On the BBB, prefer `uEnv.txt` to `saveenv` so you never write the eMMC.
6. Loading commands: `load mmc 0:1 <addr> <file>` (storage) or `tftp <addr> <file>` (network). Booting: `bootz <kernel> - <dtb>` on ARM32 [p. 150–153].
7. **TFTP loop** = the fast development cycle: rebuild kernel on the PC, reboot the board, no SD card swapping. Needs `tftpd-hpa` on the host, `ipaddr` and `serverip` in U-Boot.
8. **Safety rule:** never write to the eMMC (`mmc write`, `saveenv` while booted from eMMC, `dd` on `mmcblk1`). Keep the factory system as your fallback.

## Learning objectives

At the end of this section you can, without notes:

1. Say what `MLO` and `u-boot.img` are and which one is the SPL.
2. Configure and cross-compile U-Boot for the BBB from a clean source tree.
3. Prepare a bootable microSD card (partition, format, copy) and boot the board from it.
4. Use the U-Boot shell: inspect (`version`, `bdinfo`, `printenv`, `mmc`), load files, change the environment.
5. Explain `bootcmd`, `bootargs`, `loadaddr` and `fdtaddr`, and write a boot command by hand.
6. Boot a file served over TFTP and say what each of `ipaddr`, `serverip`, `tftp` does.

## Session plan

| Time | Activity | Output |
| --- | --- | --- |
| 0:00–0:30 | Read parts 1 to 6, redraw each diagram by hand | 4 hand-drawn diagrams |
| 0:30–0:50 | Questions in part 7, on paper | 20 written answers |
| 0:50–1:50 | Practice in part 8 (PC build, then the board) | Notes, `MLO`, `u-boot.img`, saved boot log |
| 1:50–2:00 | Check with the answer key, update `progress.md` | Score out of 20 |

---

## 1. Why U-Boot, and which U-Boot

U-Boot is the most widely used bootloader on embedded ARM, ARM64 and RISC-V boards. It initialises the hardware that remains to be initialised, gives you a shell, loads the kernel and device tree, and starts Linux [p. 126].

Where to get it [p. 127]:

| Source | Quality | Use when |
| --- | --- | --- |
| Upstream (`git.u-boot-project.org` / the `u-boot` GitHub mirror) | Reviewed, maintained long term | Your board is supported upstream: **the BBB is** |
| Vendor fork (TI, NXP, board vendor) | Often old, less reviewed | Your SoC has no good upstream support |
| Your own port | You maintain it | Custom board |

🔧 **Your setup:** the BBB is supported upstream, so you build upstream U-Boot. Use a tagged release (for example `v2024.04`, the version in your Section 0 boot log) and not the moving `master`: a tag gives a result you can reproduce in the report.

---

## 2. Configure and build

```
 U-Boot source tree                                   you get
┌───────────────────────────┐  make am335x_evm_defconfig  ┌────────────┐
│ configs/am335x_evm_defconfig ──────────────────────────► .config     │
│ arch/arm/dts/am335x-boneblack.dts                       └─────┬──────┘
└───────────────────────────┘                                   │ make CROSS_COMPILE=…
                                                                ▼
                                             u-boot.bin  u-boot.img   (full U-Boot → DDR)
                                             spl/u-boot-spl.bin  MLO  (SPL + header → SRAM)
```

How to read it: the **defconfig** is a short file listing only the options that differ from the defaults (CPU, drivers, features). `make <name>_defconfig` expands it into `.config`, exactly like the kernel [p. 128]. The build then produces **both** programs from the same tree.

The commands [p. 131, 134]:

```
export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH
export CROSS_COMPILE=arm-training-linux-musleabihf-      # trailing dash!
git clone https://github.com/u-boot/u-boot.git && cd u-boot
git checkout v2024.04                                    # a tag, not master
make am335x_evm_defconfig                                # yes, "evm": one file for all AM335x
make menuconfig                                          # optional: look, do not change yet
make DEVICE_TREE=am335x-boneblack -j$(nproc)
ls -l MLO u-boot.img                                     # the two files you need
```

Notes:

- The defconfig is named `am335x_evm` because the TI evaluation board came first. It covers every AM335x board, BBB included. The **device tree** selects the exact board [p. 134].
- Host packages U-Boot may ask for: `bison flex libssl-dev device-tree-compiler swig python3-dev python3-setuptools libgnutls28-dev bc`. The error message tells you which one is missing.
- `file u-boot` should say `ELF 32-bit LSB executable, ARM` (Section 1–2 habit).
- **Why musl does not matter here:** U-Boot runs before any OS and is built freestanding. Only GCC, binutils and the `cortex-a8` defaults matter.
- **SPL and `u-boot.img`:** the SPL is a stripped-down U-Boot, "no shell, behaviour hardcoded in C" [p. 132]. Its job is Section 0 stage 2: init clocks and DDR, load `u-boot.img`, jump to it.

---

## 3. The SD card

```
 microSD card (MBR partition table)
┌────────────────────────────────────────────┬─────────────────────────────────────────┐
│ Partition 1: FAT32, label "boot", ACTIVE   │ Partition 2: ext4, label "rootfs"       │
│  MLO          ← read by the ROM code       │  (empty for now; Section 6 fills it)    │
│  u-boot.img   ← read by the SPL            │                                         │
│  (later) zImage, am335x-boneblack.dtb      │                                         │
│  (optional) uEnv.txt                       │                                         │
└────────────────────────────────────────────┴─────────────────────────────────────────┘
```

How to read it: the ROM code only understands **FAT** and only looks in the **active** (bootable) first partition, so `MLO` goes there. Everything the boot chain reads before the kernel lives in this one small partition. The ext4 partition is only read later by Linux.

Commands (replace `/dev/sdX` by your card: **check with `lsblk` twice**; a wrong letter erases your PC disk):

```
lsblk                                   # identify the card by size
sudo umount /dev/sdX*                   # if auto-mounted
sudo sfdisk /dev/sdX << 'EOF'
label: dos
,128M,0x0c,*
,,L
EOF
sudo mkfs.vfat -F 32 -n boot   /dev/sdX1
sudo mkfs.ext4 -L rootfs       /dev/sdX2
sudo mount /dev/sdX1 /mnt && sudo cp MLO u-boot.img /mnt && sync && sudo umount /mnt
```

`0x0c` = FAT32 (LBA), `*` = bootable flag, `L` = Linux partition. The size of the first partition (128 MB) leaves room for several kernels.

---

## 4. The U-Boot shell

You reach it by pressing a key during the "Hit any key to stop autoboot" countdown on the serial console (Section 0, `picocom -b 115200`). The most useful commands [p. 136–148]:

| Goal | Command |
| --- | --- |
| List commands, get help | `help`, `help bootz` |
| Version and build date | `version` |
| Board info (RAM start and size, IP, baudrate) | `bdinfo` |
| Show variables | `printenv`, `printenv bootcmd` |
| Change a variable (RAM only) | `setenv name value`, `editenv name` |
| Persist the environment | `saveenv`, `env save` (careful: see part 5) |
| List MMC devices, select one, show partitions | `mmc list`, `mmc dev 0`, `mmc part` |
| List / read files on FAT or ext4 | `fatls mmc 0:1`, `ls mmc 0:1 /`, `load mmc 0:1 <addr> <file>` |
| Read memory, show a word | `md <addr>`, `mw <addr> <value>` |
| Network | `ping <ip>`, `tftp <addr> <file>` |
| Boot | `bootz`, `boot`, `run <variable>` |

In `mmc 0:1`, **0 is the MMC device and 1 the partition**. On the BBB, U-Boot numbers the microSD `mmc 0` and the eMMC `mmc 1` (verify with `mmc list`).

---

## 5. The environment

```
          built-in default environment (inside the u-boot binary)
                          │ used if nothing else is found
                          ▼
   ┌──────────────────────────────────────────┐
   │ environment in RAM  (what printenv shows) │ ◄── setenv / editenv  (lost at reset)
   └───────────────┬──────────────────────────┘
                   │ saveenv
                   ▼
   persistent copy: raw MMC offset, a FAT file, NAND, UBI… (build-time choice) [p. 140]
```

How to read it: all changes live in RAM first. At the next boot you start again from the built-in default (or the saved copy). This is a feature: a bad `setenv` is fixed by a reset.

Important variables [p. 152]:

| Variable | Meaning |
| --- | --- |
| `bootcmd` | commands run automatically after the countdown |
| `bootargs` | the kernel command line (Section 0, question 12) |
| `loadaddr`, `fdtaddr` | RAM addresses for the kernel and the device tree |
| `ipaddr`, `serverip`, `ethaddr` | board IP, TFTP server IP, MAC address |

Scripts: a variable can hold several commands separated by `;` and be run with `run <name>` [p. 151]:

```
setenv bootcmd 'tftp 0x81000000 zImage; tftp 0x82000000 am335x-boneblack.dtb; bootz 0x81000000 - 0x82000000'
```

🔧 **Your setup, and the eMMC trap:** on the BBB, `saveenv` writes wherever the build configured, which can be the **eMMC**. To stay safe, do not use it in this module. The standard `am335x_evm` environment reads an optional **`uEnv.txt`** file from the FAT partition at boot (check with `printenv bootenv loadbootenv uenvcmd`). Put your `setenv` lines there instead: they are applied on every boot and are saved with the card, not the eMMC.

---

## 6. Loading and booting a kernel

Two sources, same final command [p. 150–153]:

```
 FROM THE SD CARD                                   OVER THE NETWORK (TFTP)
 load mmc 0:1 ${loadaddr} zImage                    setenv ipaddr 192.168.0.100
 load mmc 0:1 ${fdtaddr} am335x-boneblack.dtb       setenv serverip 192.168.0.1
 setenv bootargs console=ttyS0,115200n8 …           tftp ${loadaddr} zImage
 bootz ${loadaddr} - ${fdtaddr}                     tftp ${fdtaddr} am335x-boneblack.dtb
                                                    bootz ${loadaddr} - ${fdtaddr}
```

```
 development PC                                  BBB
┌────────────────────┐   Ethernet cable    ┌────────────────────┐
│ tftpd-hpa           │◄───────────────────►│ U-Boot TFTP client │
│ /srv/tftp/zImage    │  UDP, no password   │ tftp 0x81000000 …  │
│ /srv/tftp/*.dtb     │                     │ then bootz         │
└────────────────────┘                     └────────────────────┘
```

How to read it: TFTP is a very simple UDP protocol with no authentication. The host serves a folder; U-Boot downloads files straight into RAM. After every kernel rebuild you copy the new `zImage` to `/srv/tftp` and reset the board: no SD card handling [p. 150].

Addresses: load the kernel and the `.dtb` at **different, non-overlapping** DDR addresses. A kernel `zImage` is a few MB and decompresses near the start of RAM, so do not load it right at `0x80000000`. `0x81000000` for the kernel and `0x82000000` for the `.dtb` are safe choices on the BBB; compare with what `printenv loadaddr fdtaddr` shows, and **trust what you see on your board** (Section 0).

`bootz <kernel> <initrd> <fdt>`: the `-` means "no initramfs" [p. 152]. `booti` is the ARM64/RISC-V equivalent, `bootm` is for legacy U-Boot images or FIT images [p. 154].

### Common mistakes (read twice)

| Mistake | What you see | Fix |
| --- | --- | --- |
| `CROSS_COMPILE` without the final `-` | `…musleabihfgcc: not found` | End the prefix with `-` |
| Forgot `CROSS_COMPILE` | Build uses the x86 gcc, errors on ARM-only code | `export` it once per terminal |
| Missing host package | `fatal error: openssl/…` or `dtc: not found` | Install `libssl-dev`, `device-tree-compiler`… |
| SD partition not FAT or not active | Board silent after power-on | `sfdisk` with `*`, `mkfs.vfat` |
| Old system boots instead of the SD | Factory eMMC system starts | Hold **S2** at power-on (Section 0) |
| `MLO` from one U-Boot version, `u-boot.img` from another | SPL prints, then stops | Copy both from the same build |
| Wrong `ipaddr`/`serverip`, host firewall | `tftp` shows `T T T…` timeouts | Same subnet, `ping` first, allow UDP 69 |
| Kernel and DTB addresses overlap | Hang after "Starting kernel" | Use addresses far apart |
| `saveenv` while booted from eMMC | Factory environment modified | Use `uEnv.txt` instead |

---

## 7. Questions — answer by hand, on paper

Write full sentences. **Questions 1 to 10 without looking back at the lesson.**

**Concepts**

1. What are the two programs built from one U-Boot source tree? Which file name does each have on the BBB, and where does each run?
2. What does a `*_defconfig` file contain, and why is the BBB built with `am335x_evm_defconfig`?
3. Write the commands to configure and cross-compile U-Boot for the BBB with your toolchain, starting from a fresh clone.
4. Why does it not matter that your toolchain's C library is musl when building U-Boot?
5. Why is it better to build a tagged U-Boot release than the current `master` for your project report?

**SD card and boot chain**

6. What are the layout and the format of the SD card partition that holds `MLO`? Which flag must it carry?
7. Why do you copy `MLO` and `u-boot.img` from the same build? What do you see on the console if they do not match?
8. What does the SPL do that full U-Boot cannot do, and why? (Use the memory map of Section 0.)
9. You inserted your freshly prepared card and the factory system boots. Why, and what do you do?
10. List the stages that read files on the SD card in order, and the file each one reads.

**The shell and the environment**

11. What is the U-Boot environment? Where does it live at run time, and what happens to a `setenv` at the next reset?
12. Difference between `setenv` and `saveenv`. Why do we avoid `saveenv` on the BBB in this module? What do we use instead?
13. What does `load mmc 0:1 0x81000000 zImage` do? What do the `0` and the `1` mean?
14. What are `bootcmd` and `bootargs`? Which one runs automatically, and which one does the kernel receive?
15. Why must the kernel and the device tree be loaded at addresses that do not overlap? How do you find the safe default addresses on your board?

**Booting and network**

16. Explain `bootz 0x81000000 - 0x82000000`: each of the three arguments.
17. When do you use `booti` and `bootm` instead of `bootz`?
18. List everything you must configure (host and board) to boot a kernel over TFTP.
19. TFTP shows `T T T T`. Give three possible causes.
20. Write a complete `bootcmd` that loads a kernel and device tree over TFTP and starts the kernel with a command line for a serial console and an NFS root (the NFS details come in Section 6: write `root=/dev/nfs` and say what is missing).

**Bonus (diagnosis, no answer in the lesson)**

21. The log shows `U-Boot SPL 2024.04` then `Trying to boot from MMC1` then `*** Warning - bad CRC, using default environment`, then the U-Boot prompt works. Is this a failure? Explain.
22. `fatload mmc 0:1 …` says `** Bad device mmc 0 **`. Name two possible causes.

---

## 8. Hands-on practice — no AI

For each step, write in your notebook: the command, what it showed, and why. If something fails, read the error, use `man`, the Bootlin slides, or the official U-Boot documentation.

### 8.1 Build U-Boot (PC, about 30 min)

a. Clone, checkout a tag, build as in part 2. Note the number of seconds the build took and the sizes (`ls -l MLO u-boot.img`).

b. `file u-boot spl/u-boot-spl` → which architecture? `arm-training-linux-musleabihf-readelf -A u-boot | grep -E 'CPU_name|VFP'` → which CPU is it built for? Compare with your `hello` from Section 1.

c. `make menuconfig`: find `Command line interface` and one setting for the **environment location** (`Environment` menu). **Do not change anything.** Write down where the environment is stored for the BBB.

d. Compare your `MLO` with the one in `~/development/embedded-linux-bbb-labs/bootloader/data` (Section 0 practice 7.1d): sizes, first 8 bytes.

### 8.2 Prepare the SD card (PC, about 20 min)

Follow part 3. Before `sfdisk`, write in your notebook the output of `lsblk` and the device you chose. Then `sudo fdisk -l /dev/sdX` to check the active flag, `ls /mnt` after copying.

### 8.3 Boot from the SD card (board + serial cable, about 20 min)

a. Insert the card, **hold S2**, power on, release after 3 s, watch with `picocom -b 115200 --logfile uboot.log /dev/ttyUSB0`.

b. In `uboot.log` find: the SPL line, the U-Boot line (is it **your** build? check the build date with `version`), and the boot device line.

c. Stop in U-Boot and run: `version`, `bdinfo`, `printenv bootcmd bootargs loadaddr fdtaddr`, `mmc list`, `mmc dev 0`, `mmc part`, `fatls mmc 0:1`. Which files do you see? Write `loadaddr` and `fdtaddr` on the memory map of Section 0.

### 8.4 Environment (about 10 min)

`setenv hello world`, `printenv hello`, `reset`, `printenv hello`. What happened and why? Then create `uEnv.txt` on the FAT partition with one `setenv` line, reboot, and find out whether it is applied (`printenv bootenv uenvcmd` tells you what the standard environment does with it).

### 8.5 TFTP (board + Ethernet cable, about 30 min)

a. On the PC: `sudo apt install tftpd-hpa`, put any small file in `/srv/tftp`. Give the PC interface a fixed address on the same subnet (for example `192.168.0.1/24`).

b. In U-Boot: `setenv ipaddr 192.168.0.100`, `setenv serverip 192.168.0.1`, `ping 192.168.0.1`, `tftp 0x81000000 <your file>`. What does U-Boot print? Check the size with `printenv filesize`. Check the content with `md 0x81000000`.

c. Write on paper the `bootcmd` you will use in Section 4 once you have a kernel.

**Safety:** do not run `saveenv`, `mmc write`, `fastboot`, or anything on `mmc 1` (the eMMC) in this section.

### 8.6 No board or serial cable yet?

Do 8.1 and 8.2 fully (the card is prepared in advance). Read the "U-Boot" chapter [p. 126–156] and redraw the SD card layout and the environment diagram from memory. Then write the `bootcmd` of 8.5c.

---

## 9. Self-check and scoring

Score each objective honestly, then copy the scores into `progress.md`, row 3.

| Level | Meaning |
| --- | --- |
| 0 | I can't do it |
| 1 | I can do it with my notes open |
| 2 | I can do it without notes |
| 3 | I can explain it to someone else and answer their "why" |

| Objective | Score (0–3) |
| --- | --- |
| Say what `MLO` and `u-boot.img` are |  |
| Configure and cross-compile U-Boot for the BBB |  |
| Prepare a bootable SD card and boot from it |  |
| Use the U-Boot shell (inspect, load, `setenv`) |  |
| Explain and write `bootcmd`, `bootargs`, load addresses |  |
| Boot over TFTP and explain each setting |  |

**Pass mark for moving to Section 4:** questions ≥ 16/20, every objective ≥ 2. Anything at 0 or 1 goes in the "To redo" column of `progress.md`.
