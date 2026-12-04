# Section 3 — Answer key

**Lesson:** `S03-uboot-bbb.md`. Open this file **only after** writing all your answers.

**How to score:** 1 point per answer that contains the key idea (in **bold**), 0.5 if it is partly there. Your wording can differ and still be right. For each wrong or incomplete answer, write the correct version by hand next to yours and note *why* you missed it. Then copy your score into `progress.md`, row 3.

---

**1.** The **SPL** (file `MLO`, runs from **internal SRAM**) and **full U-Boot** (file `u-boot.img`, runs from **DDR**) [p. 132, 134].

**2.** A short file listing **only the options that differ from the defaults** (CPU type, drivers, features); `make <name>_defconfig` expands it into `.config` [p. 128]. `am335x_evm_defconfig` is **one configuration for all AM335x boards**; it is named after the first board (the TI EVM) and the **device tree** (`am335x-boneblack`) selects the exact board [p. 134].

**3.**
```
export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH
export CROSS_COMPILE=arm-training-linux-musleabihf-
git clone <u-boot repo> && cd u-boot && git checkout <tag>
make am335x_evm_defconfig
make DEVICE_TREE=am335x-boneblack -j$(nproc)
```
Result: `MLO` and `u-boot.img`. The trailing dash of `CROSS_COMPILE` is required.

**4.** U-Boot runs **before any operating system** and is built **freestanding, without a C library**. Only the **compiler, binutils and CPU options** (cortex-a8) matter. musl matters again for BusyBox and the rootfs (Section 6).

**5.** A tag is a **fixed, reproducible** version: anyone can rebuild the same bits and compare results. `master` changes every day, so a report built on it cannot be reproduced and a new commit may break the BBB.

**6.** **First partition, FAT (FAT32 here), with the boot (active) flag**, containing the file named `MLO` (then `u-boot.img`, kernel, dtb). The ROM code only understands FAT and only looks in the active partition (Section 0, question 8).

**7.** The SPL loads `u-boot.img` and they share **internal structures, board config and DDR setup** from the same build, so a mismatch is unsafe. Typical symptom: **the SPL banner prints, then nothing** (or a hang/crash, "bad magic" type error), because full U-Boot never starts (Section 0, bonus 21).

**8.** The SPL **initialises the clocks and the DDR3 controller** and then loads `u-boot.img` into DDR. The ROM cannot do it because the **DDR is unusable at power-on** and the ROM can only load into the **~100 KB internal SRAM**, too small for full U-Boot; the SPL fits in SRAM.

**9.** The ROM tries the **eMMC before the microSD**, and the eMMC contains a valid `MLO`, so it never looks at the card. **Hold S2 while powering on** (release after about 3 s). (Do not erase the eMMC.)

**10.** **ROM code → `MLO`** (from the FAT partition, raw sectors also possible), **SPL → `u-boot.img`**, **U-Boot → `zImage` + `.dtb`** (and `uEnv.txt` if the environment loads it), **the kernel then mounts the rootfs** (partition 2 or NFS), not from the FAT partition.

**11.** A set of **key/value variables** (`bootcmd`, `bootargs`, `ipaddr`…) that control U-Boot behaviour and scripts [p. 139]. At run time it lives **in RAM**. A `setenv` is **lost at reset**, unless it was saved (`saveenv`); the next boot starts from the built-in default or the saved copy.

**12.** `setenv` changes the variable **in RAM only**; `saveenv` **writes the whole environment to persistent storage** [p. 141]. On the BBB the saved location can be the **eMMC**, and we must not write to the eMMC (factory system is the fallback). Use a **`uEnv.txt`** file on the FAT partition of the SD card instead.

**13.** It **reads the file `zImage` from partition 1 of MMC device 0** (the microSD, FAT or ext4) **and stores it in RAM at 0x81000000**. `0` = MMC device number (from `mmc list`), `1` = partition number.

**14.** `bootcmd` = **list of commands U-Boot runs automatically after the countdown**. `bootargs` = **the kernel command line**, passed to the kernel (U-Boot puts it in the `chosen` node of the device tree [p. 215]). `bootcmd` runs; the kernel receives `bootargs`.

**15.** The `.dtb` could **overwrite the kernel** (or the kernel's decompressed image/stack could overwrite the dtb), so the kernel crashes or hangs after "Starting kernel". The safe defaults are shown by **`printenv loadaddr fdtaddr`** on your board, and by `bdinfo` for the RAM range.

**16.** `0x81000000` = **address of the zImage in RAM**; `-` = **no initramfs** (initrd address not used); `0x82000000` = **address of the device tree blob in RAM** [p. 152].

**17.** **`booti`** for an uncompressed ARM64 (or RISC-V) `Image`; **`bootm`** for a kernel in a legacy U-Boot image (uImage) or a **FIT** image [p. 152, 154]. `bootz` is for ARM32 zImage.

**18.** **Host:** TFTP server (`tftpd-hpa`) with the files in `/srv/tftp`, host IP on the same subnet as the board, firewall open on UDP 69, Ethernet cable. **Board (U-Boot):** `ipaddr`, `serverip` (and `ethaddr` if not set), then `tftp <addr> <file>` [p. 150].

**19.** Any three: **wrong or missing `serverip`/`ipaddr`** or different subnets; **cable or link problem**; **host firewall** blocking UDP 69; **TFTP server not running** or file not in `/srv/tftp` or unreadable; **wrong file name** (case matters); PC interface without its fixed address.

**20.** For example:
```
setenv bootcmd 'tftp 0x81000000 zImage; tftp 0x82000000 am335x-boneblack.dtb; setenv bootargs console=ttyS0,115200n8 root=/dev/nfs rw; bootz 0x81000000 - 0x82000000'
```
Missing for NFS root: **`ip=` (board IP or dhcp)** and **`nfsroot=<server>:<path>,nfsvers=3,tcp`** (Section 6, [p. 228]).

**21 (bonus).** **Not a failure.** The SPL found its boot device and U-Boot started. The warning means **no saved environment was found (or its CRC is wrong), so U-Boot uses the built-in default environment**. Normal on a fresh SD card.

**22 (bonus).** Likely: **no card in the slot, bad contact, or an unsupported/corrupt card** (so `mmc 0` does not exist); **wrong device number** (the microSD is not `0`; check `mmc list`); the controller was not initialised, **run `mmc dev 0` / `mmc rescan` first**.

---

## Practice checks (read only if stuck for more than 10 minutes)

- **8.1a:** a first build takes a minute or two on a modern PC with `-j$(nproc)`. `MLO` is roughly 100 KB or less; `u-boot.img` is about 1 MB.
- **8.1b:** `file u-boot` → `ELF 32-bit LSB executable, ARM, EABI5`. `readelf -A` should show an ARMv7 CPU (`Tag_CPU_arch: v7`); U-Boot may be built with software floating point (`Tag_ABI_VFP_args` absent): that is normal, it is freestanding code.
- **8.1c:** in `Environment` you see where the environment is stored (MMC, FAT file, NAND…). Write down what **your** build says, and compare with the SD card behaviour you see in 8.3/8.4.
- **8.1d:** if the two `MLO` differ in size, the versions differ. Both start with the 8-byte header: size, then load address `0x402F0400` (Section 0, 7.1d).
- **8.3b:** `version` prints the U-Boot version and build date: if the date is today, you booted **your** build, not the factory one.
- **8.4:** after `reset`, `printenv hello` says `## Error: "hello" not defined`: the variable lived in RAM only. For `uEnv.txt`, the standard `am335x_evm` environment loads it with a variable such as `loadbootenv` and runs `uenvcmd` if the file defines it; the exact names are in your `printenv`, **read them, do not assume**.
- **8.5b:** a successful `tftp` prints `Bytes transferred = N (… hex)` and sets `filesize`. `T` characters mean timeouts; `#` characters mean blocks received.
