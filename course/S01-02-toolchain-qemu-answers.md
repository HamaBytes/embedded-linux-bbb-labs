# Sections 1 & 2 — Answer key

**Lesson:** `S01-02-toolchain-qemu.md`. Open this file **only after** writing all 20 answers.

**How to score:** 1 point per answer that contains the key idea, 0.5 if it is partly there. Your wording can differ and still be right. For each wrong or incomplete answer, write the correct version by hand next to yours and note *why* you missed it. Then copy your score into `progress.md`, rows 1 and 2.

---

1. build = where the toolchain was compiled, host = where the toolchain runs, target = where its output runs. Yours: PC (x86-64), PC (x86-64), BBB (ARM Cortex-A8).
2. The target is too restricted (storage, memory), much slower than the PC, and you may not want development tools on it; at first it has no system or compiler at all [p. 50]. The PC builds in minutes what the board would build in hours, if it could.
3. `arm` = 32-bit ARM architecture, `training` = vendor (free text), `linux` = OS, `musl` = C library, `eabi` = ARM Embedded ABI, `hf` = hard float. `arm-none-linux-gnueabihf` can build Linux programs: its OS part is `linux` (`none` is only the vendor) and it has a Linux-ready C library (glibc). `arm-none-eabi` is bare-metal (OS = `none`, no Linux C library): only firmware, bootloader or kernel code [p. 52, 65].
4. binutils (assembler, linker, object tools), GCC (compiler + driver), C library (musl: standard functions and syscall wrappers), kernel headers (Linux 6.6: syscall numbers, constants and kernel structures for the libc). glibc: LGPL, standard and fast, but big. uClibc-ng: LGPL, very configurable, small, supports no-MMU, not in Yocto. musl: MIT, small and simple, best for static binaries [p. 60–62].
5. The target's headers and libraries stored inside the toolchain, used instead of the PC's `/usr/include` and `/usr/lib`. `arm-training-linux-musleabihf-gcc -print-sysroot`.
6. `.c` → cpp → `.i` (`-E`) → cc1 → `.s` (`-S`) → as → `.o` (`-c`) → ld → ELF (no flag).
7. The kernel interface is backward compatible: binaries built with older headers keep working on a newer kernel. Built with newer headers, the libc or program may use syscalls or structures that the older kernel does not have, and then it breaks [p. 58]. The Section 4 kernel must be 6.6 or newer.
8. Advantages: runs with no libraries on the target (empty rootfs), runs in `qemu-arm` without `-L`, no version mismatch with the target's libs. Drawback: bigger binaries, and each program carries its own copy of libc (no sharing, updates need a rebuild).
9. The ELF's interpreter (the dynamic loader, for musl armhf likely `/lib/ld-musl-armhf.so.1`) is missing from the rootfs, and the kernel reports that as `not found`. Fixes: link with `-static`, or copy the loader and libc from the sysroot into the rootfs.
10. The ABI defines calling conventions (how arguments, return values and syscalls are passed) and structure layout [p. 68]. soft: no FPU instructions, floats in integer registers. softfp: FPU instructions, floats still passed in integer registers. hard: FPU instructions, floats passed in VFP registers. Hard and softfp disagree on where float arguments are, so calls between them read the wrong registers; the linker refuses to mix them.
11. The x86 kernel reads the ELF header (Machine: ARM) and has no handler to run it. It can run anyway if `qemu-user-static` is registered in `binfmt_misc`, which sends ARM binaries to QEMU automatically.
12. It emulates an ARM CPU for one Linux program. It takes the kernel from the host: syscalls are translated and passed to your x86 kernel.
13. A whole machine: CPU, RAM, interrupt controller, UART, storage, network. It boots its own bootloader and kernel.
14. `qemu-system-arm`, because the syscall is added to your ARM kernel, and only system mode runs your kernel. `qemu-arm` would forward the call to the host kernel, which does not have it (`ENOSYS`).
15. Build it by hand (full understanding), download a pre-compiled toolchain (simplest), or use a build tool such as crosstool-ng, Buildroot or Yocto (simple and configurable, can be rebuilt) [p. 72–78]. Then: `ct-ng list-samples`, `ct-ng <sample>`, `ct-ng menuconfig`, `ct-ng build` (or `build.N`).
16. A complete GCC needs a C library, and the C library needs a compiler to be built. So: first-stage bare-metal GCC (no libc) → build the C library (musl) with it → final GCC for Linux with that libc [p. 72].
17. Check `dmesg` or `journalctl -k -b -1` for OOM-killer messages, and the end of `build.log` for the last step. Resume with fewer jobs and saved steps: `ct-ng list-steps`, then `ct-ng build.4 RESTART=<step>` (needs "Save intermediate steps" turned on).
18. `export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH` and `export CROSS_COMPILE=arm-training-linux-musleabihf-` (plus `ARCH=arm` for the kernel). Makefiles append `gcc`, `ld`, `objcopy`… directly to the prefix, so without the dash the names are wrong.
19. U-Boot runs before any OS and is built freestanding, without a C library. musl matters again in Section 6, for BusyBox and the root filesystem (and every user-space program after that).
20. `file u-boot` (ELF 32-bit LSB, ARM). `MLO` and `u-boot.img` go on the first FAT partition of the SD card.

---

## Practice checks (read only if stuck for more than 10 minutes)
- 12.a: 6.6.x gives a code of 6×65536 + 6×256 + x = 394752 + x.
- 12.c: the static binary is much bigger; the dynamic one shows an interpreter line.
- 12.d: `./hello-static` → `Exec format error` (unless binfmt_misc has qemu-arm); `qemu-arm ./hello-dyn` fails because it looks for the loader in the host's `/lib`; `-L <sysroot>` fixes it.
