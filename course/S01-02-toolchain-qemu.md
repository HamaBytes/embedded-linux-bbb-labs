# Sections 1 & 2 — Cross-compilation, QEMU, and the cross toolchain in depth

| | |
| --- | --- |
| **Module link** | T1, T2 · AA2 (implement an ARM cross toolchain) |
| **Time** | 90 minutes |
| **Needs the board?** | No. Everything runs on your PC |
| **Rule** | No AI, no copy-paste of answers. Pen and paper for the notes and questions, your own hands on the keyboard for the practice |
| **Answer key** | `S01-02-toolchain-qemu-answers.md`. Open it only after you have written every answer |
| **Progress tracker** | `progress.md`, rows 1 and 2. Update them at the end of the session |
| **Source** | Bootlin *Embedded Linux system development* slides (`embedded-linux-slides.pdf`), pages 48–85 ("Cross-compiling toolchains"). Page numbers are given as **[p. N]**. QEMU (part 7) is not in these slides |
| **Lab board** | The concepts are general. Every **🔧 Your setup** box shows them on your own toolchain and the BeagleBone Black |
| **PDF version** | `sections-1-2-course.pdf` (this lesson, printed; the older BBB-only PDF is in `_old-2026-11-28b/`) |
| **Your toolchain** | crosstool-ng · `arm-training-linux-musleabihf` · GCC 15.2 · musl · Linux 6.6 headers · cortex-a8 · VFPv3 · hard float · in `~/x-tools/` |

> **Diagrams:** every diagram here is plain text so you can redraw it by hand. Copy each one into your notebook from memory after reading its part.

## Résumé: the 8 things to remember

1. **build** = where the toolchain was compiled, **host** = where it runs, **target** = where its programs run. Yours: PC, PC, BBB. Host ≠ target = cross-compiling.
2. **Tuple** = 3 or 4 parts: architecture · (vendor) · OS (`none` for bare metal) · ABI/C library [p. 52]. `arm-linux-gnueabihf` = Linux toolchain, `arm-none-eabi` = bare-metal toolchain [p. 65]. Tool **prefix** = tuple + a trailing dash.
3. A toolchain = **binutils + GCC + C library + kernel headers** (+ optional GDB) [p. 53], plus the **sysroot** (target headers and libraries, found with `-print-sysroot`). The C library (**glibc**, **uClibc-ng**, **musl**) is chosen when the toolchain is built [p. 59].
4. **Pipeline:** `.c` → cpp (`-E`) → cc1 (`-S`) → as (`-c`) → ld → ARM ELF. Only cpp and ld touch the sysroot.
5. **Static** = libc inside the binary: runs on an empty rootfs and in `qemu-arm` without `-L`. **Dynamic** = needs the loader + `.so` in the rootfs; if the loader is missing you get `not found`.
6. The **ABI** fixes calling conventions and structure layout; the whole system must use one [p. 68]. On ARM32: soft and softfp pass floats in `r0`/`r1`, hard (EABIhf, yours) in VFP registers. Hard cannot be mixed with the other two.
7. `Exec format error` = ARM binary on an x86 kernel. **`qemu-arm`** runs one program on the host kernel; **`qemu-system-arm`** runs a whole ARM machine with your kernel, so only it can test the T3 syscall.
8. Three ways to get a toolchain: build by hand (hard), **download a pre-compiled one**, or use a **build tool** (crosstool-ng, Buildroot, Yocto) [p. 72–78]. **crosstool-ng** builds GCC twice (first-stage GCC → C library → final GCC). A build that dies with no error at high `-j` is likely out of memory: fewer jobs, `RESTART=<step>`. Before U-Boot: `PATH`, `CROSS_COMPILE=…-` (dash!), `ARCH=arm`.

## Learning objectives

At the end of this section you can, **without notes**:

1. Define build, host and target, and say why embedded work is cross-compiled.
2. Decode any toolchain tuple (Linux or bare-metal), name the 4 components plus the sysroot, and compare the C libraries.
3. Draw the compile pipeline from `.c` to an ARM ELF, with the `gcc` flag that stops at each stage.
4. Explain static vs dynamic linking, and diagnose `not found` on a binary that exists.
5. Explain the soft, softfp and hard float ABIs, and why they cannot be mixed.
6. Explain `Exec format error`, and choose between `qemu-arm` and `qemu-system-arm`.
7. Name the three ways to obtain a toolchain, rebuild yours with crosstool-ng, and recover from a failed build.
8. Set `PATH`, `CROSS_COMPILE` and `ARCH` correctly for Section 3 (U-Boot).

## Session plan

| Time | Activity | Output |
| --- | --- | --- |
| 0:00–0:35 | Read parts 1 to 9, redraw each diagram **by hand** | Handwritten notes + 5 diagrams |
| 0:35–0:55 | Questions in part 11, on paper | 20 written answers |
| 0:55–1:20 | Practice in part 12, on your PC | Notes + command outputs |
| 1:20–1:30 | Check with the answer key, update `progress.md` | Score out of 20 |

---

## 1. Build, host, target

| Word | Meaning | In your setup |
| --- | --- | --- |
| **build** | machine where the *toolchain* was compiled | your PC (x86-64) |
| **host** | machine where the *toolchain runs* | your PC (x86-64) |
| **target** | machine where the *programs it produces run* | BBB (ARM Cortex-A8) |

- **Native** toolchain: runs on your PC and generates code for your PC (`gcc`, usually x86) [p. 50].
- **Cross** toolchain: runs on your PC but generates code for the target. It is the normal choice because the target is **too restricted** (storage, memory), **much slower** than your PC, and you may **not want development tools installed on it** [p. 50].

```
                     the toolchain runs on     the binary it produces runs on
 native toolchain    x86 PC                    x86 PC
 cross toolchain     x86 PC                    ARM (or RISC-V, MIPS…) board        [p. 51]
```

> **🔧 Your setup:** build = host = your Pop!_OS PC (x86-64), target = BeagleBone Black (ARM Cortex-A8). The BBB is slow, small, and has no compiler at first.

```
        YOUR PC  (build = host, x86-64)                    BBB  (target, ARM)
 ┌──────────────────────────────────────────────┐     ┌───────────────────────┐
 │                                              │     │                       │
 │  ① hello.c         ② arm-…-gcc      ③ hello  │  ④  │  ⑤ ./hello            │
 │  (text, any CPU) ─► (an x86 program ─► (ARM  │ ──► │  "Hello world"        │
 │                      that WRITES     machine │copy │  (the ARM CPU         │
 │                      ARM code)       code)   │     │   understands it)     │
 │                                              │     │                       │
 │  ✗ ./hello here → "Exec format error"        │     │                       │
 └──────────────────────────────────────────────┘     └───────────────────────┘
```

**How to read it:**
① Your source code is just text: it belongs to no CPU.
② The cross compiler is an **x86 program** (it runs on your PC) but it **outputs ARM instructions**. That mismatch is the whole idea of "cross".
③ The result is an ARM binary. Your PC's CPU can't run it (the ✗).
④ You copy it to the board (SD card, network, or later inside a rootfs).
⑤ The ARM CPU runs it.

Memory trick: **host = where the compiler lives, target = where the program lives.**

## 2. The architecture tuple and the toolchain prefix

Build systems name machines with a **tuple** of 3 or 4 parts [p. 52]:

1. **architecture**: `arm`, `aarch64`, `riscv64`, `mips64el`, `x86_64`…
2. **vendor** (optional): free text
3. **OS**: `linux`, or **`none`** when no operating system is targeted
4. **ABI / C library**: `gnueabihf` (glibc, ARM hard-float), `musleabihf`, `uclibcgnueabihf`, `eabi`…

Examples: `arm-linux-gnueabihf`, `mips64el-linux-gnu`, `arm-vendor-none-eabihf`. The tuple is used to configure software for a platform, and as the **prefix** of the cross tools: `gcc` = native, `arm-linux-gnueabihf-gcc` = cross.

**Linux vs bare-metal toolchain** [p. 65]:

| | Linux toolchain | Bare-metal toolchain |
| --- | --- | --- |
| C library | a Linux-ready one, using Linux system calls | none, or a minimal one not tied to an OS |
| Can build | Linux user-space programs **and** bare-metal code (bootloader, kernel, firmware) | only bare-metal code (firmware, bootloader, kernel) |
| Tuple | OS = `linux`: `arm-linux-…`, `arm-none-linux-gnueabihf` | OS = `none`: `arm-none-eabi` |

Note the trap: in `arm-none-linux-gnueabihf` the `none` is the **vendor**, the OS is still `linux`. In `arm-none-eabi` there are only 3 parts and `none` is the OS. (An STM32 firmware uses a bare-metal toolchain like `arm-none-eabi`.)

### 🔧 Your tuple: `arm-training-linux-musleabihf`

```
  arm  -  training  -  linux  -  musl  eabi  hf
  │       │            │         │     │     └─ hard float: float args in VFP registers
  │       │            │         │     └─────── ARM Embedded ABI (calling convention)
  │       │            │         └───────────── C library = musl
  │       │            └─────────────────────── OS = Linux (user-space programs)
  │       └──────────────────────────────────── vendor: free text (you chose "training")
  └──────────────────────────────────────────── CPU architecture: 32-bit ARM
```

**How to read it:** read left to right, from the hardware up to the software:
**which CPU** (`arm`) → **who made it** (`training`) → **which OS** (`linux`) → **which libc + calling rules** (`musleabihf`).
Compare with your PC's own (native) compiler, `x86_64-linux-gnu`: CPU `x86_64`, OS `linux`, libc `gnu` (glibc). Same pattern, different values.

Every tool is named `<tuple>-<tool>`: `arm-training-linux-musleabihf-gcc`, `…-ld`, `…-objdump`, `…-readelf`, `…-strip`, `…-objcopy`.
The **prefix** is the tuple **plus a trailing dash**: `arm-training-linux-musleabihf-`. Remember the dash (part 9).

## 3. The 4 components of a toolchain (+ sysroot)

A GCC toolchain = **binutils + C/C++ compiler + C/C++ libraries + kernel headers**, plus an optional **GDB** debugger [p. 53].


| Component | What it gives you | Yours |
| --- | --- | --- |
| **binutils** [p. 54] | `as` (assembler), `ld` (linker), `ar`/`ranlib` (static `.a` libraries), `objdump`, `readelf`, `size`, `nm`, `strings` (inspect), `objcopy` (modify), `strip` (remove debug parts) | from ct-ng |
| **GCC** | the compiler (`cc1`) and the driver `gcc` that runs all the steps | 15.2 |
| **C library** | `printf`, `malloc`… and the wrappers that make syscalls | musl |
| **Kernel headers** | syscall numbers, structs, constants (`<linux/…>`) for the libc | Linux 6.6 |

```
  ~/x-tools/arm-training-linux-musleabihf/
  │
  ├── bin/                         ← TOOLS that run on your PC (x86 programs)
  │     arm-…-gcc   (GCC)              compile
  │     arm-…-as    (binutils)         assemble
  │     arm-…-ld    (binutils)         link
  │     arm-…-readelf, objdump…        inspect
  │
  └── arm-training-linux-musleabihf/sysroot/    ← FILES for the BBB (ARM)
        ├── usr/include/stdio.h …     musl headers       ┐ used when
        ├── usr/include/linux/…       kernel headers 6.6 ┘ compiling (step ①)
        └── lib/  usr/lib/            musl libc.a, libc.so  used when linking (step ④)
```

**How to read it:** the toolchain is two halves. The top half (`bin/`) are **x86 tools** you run (sometimes with short symlinks such as `arm-linux-gcc`). The bottom half, `<tuple>/sysroot`, holds **target files**: `lib/` (C library, GCC runtime, C++ library) and `usr/include/` (C library and kernel headers) [p. 84]. (The exact sysroot path can differ: trust `-print-sysroot`.)

- **Sysroot** = the target's mini root filesystem inside the toolchain: target headers (`usr/include`) and libraries (`lib`, `usr/lib`). The compiler looks there, *not* in your PC's `/usr/include`. Find it: `arm-…-gcc -print-sysroot`.
- **Kernel headers rule:** headers version **≤** the kernel that runs on the board. Yours are 6.6, so the kernel you build in Section 4 must be **6.6 or newer**.
- **GCC needs a libc, the libc needs a compiler:** that is why crosstool-ng builds in passes (part 8).

### 3.1 Kernel headers in detail [p. 56–58]
- The C library and programs need, from the kernel: **system call numbers** (`<asm/unistd.h>`: `#define __NR_read 3`…), **constants** (`O_RDWR` in `<linux/fcntl.h>`), **data structures** (`struct stat` in `<asm/stat.h>`).
- They come from the kernel's `include/uapi/` and `arch/<arch>/include/uapi/`, extracted with **`make headers_install`**.
- The kernel → user-space interface is **backward compatible**. Headers **older** than the running kernel: works, but cannot use the new syscalls. Headers **newer** than the running kernel: works only if the program avoids the new features, otherwise it breaks. Hence the safe rule above.

### 3.2 Choosing the C library [p. 59–64]
The C library is the interface between applications and the kernel, and provides the standard C API. **It is chosen when the toolchain is built**, because GCC is compiled against one specific C library.

| Library | License | Strengths | Limits | Size (armv7hf libc) |
| --- | --- | --- | --- | --- |
| **glibc** | LGPL | performance, standards, on every desktop Linux | big for small systems | ~1.5 MB |
| **uClibc-ng** | LGPL | very configurable, the only one supporting **ARM no-MMU** | no guaranteed binary compatibility; supported by Buildroot, **not Yocto** | ~712 KB |
| **musl** | **MIT** | small, fast, simple; great for **static** executables; used by Alpine Linux | | ~748 KB |
| newlib, klibc | — | very small static programs (bare metal, initramfs) | not full POSIX | — |

**Bootlin's advice:** start with **glibc** (most standard); move to uClibc-ng or musl if size matters (boot time, RAM filesystems, container images); for **static** executables, musl is easier because of its permissive license. Missing features in a small libc can cause trouble.

**LLVM** (Clang, LLD, LLDB, MIT/BSD licenses) is an alternative compiler suite, but not yet widespread in embedded Linux [p. 66].

## 4. The compile pipeline

```
  FILE            TOOL (program)          WHAT IT DOES                           STOP HERE WITH
 ─────────────────────────────────────────────────────────────────────────────────────────────
  hello.c         (you wrote it)          C source, uses #include <stdio.h>
     │
     ▼  ①         cpp   preprocessor      pastes in stdio.h (from the SYSROOT),   gcc -E → hello.i
  hello.i                                 expands #define, removes comments
     │
     ▼  ②         cc1   compiler          C → ARM assembly text                   gcc -S → hello.s
  hello.s                                 (uses -mcpu=cortex-a8, hard float)
     │
     ▼  ③         as    assembler         assembly text → ARM machine code,       gcc -c → hello.o
  hello.o                                 but printf is still an empty "hole"
     │
     ▼  ④         ld    linker            fills the holes: adds printf from       (no flag)
  hello                                   musl + start-up code (crt files)        → hello
  (ELF 32-bit ARM, ready to run on the BBB)
```

**How to read it:** each arrow is **one program** turning one file into the next.
- Only steps ① and ④ touch the **sysroot**: ① reads its *headers* (`stdio.h`), ④ reads its *libraries* (`libc.a` / `libc.so`).
- Only step ② decides **which CPU instructions** are used. That's where `cortex-a8` and hard float matter.
- After ③ the code is ARM, but it **can't run yet**: `printf` is a call to an address that is still unknown. ④ fills it in.

Memory trick: **"Pre-Compile-Assemble-Link" → E, S, c, (nothing).**

- `gcc` is only a **driver**: it calls the other programs. `gcc -v` shows each call.
- **CPU options** decide which instructions `cc1` may use [p. 70]: `-march` = instruction set, `-mtune` = optimise for a CPU, `-mcpu` = both at once (the slides' example: `-mcpu=cortex-a8` implies `-march=armv7` and `-mtune=cortex-a8`). A GNU toolchain targets **one architecture**; the values chosen when it is built become the **defaults** and are used to compile the C library. (LLVM supports several architectures at once.)
- **🔧 Yours:** `-mcpu=cortex-a8 -mfpu=vfpv3 -mfloat-abi=hard` are built-in defaults (`--with-cpu`, `--with-fpu`, `--with-float`: see `arm-…-gcc -v`).
- Check the result: `file hello`, `readelf -h hello` (Machine: ARM), `readelf -A hello` (CPU and FP ABI).

## 5. Static vs dynamic linking

| | Static (`-static`) | Dynamic (default) |
| --- | --- | --- |
| libc code | copied **into** the binary | stays in `libc.so`, loaded at run time |
| Size | bigger | smaller |
| Needs on target | nothing (just the kernel) | the **dynamic loader** + `.so` files in the rootfs |
| Under `qemu-arm` | runs directly | needs `qemu-arm -L <sysroot> ./hello` |
| Typical error if missing | — | `./hello: not found` although the file exists |

```
 STATIC: hello-static                       DYNAMIC: hello-dyn
 ┌───────────────────────┐                  ┌───────────────────────┐
 │ your code: main()     │                  │ your code: main()     │
 │ printf  (copy of musl)│                  │ printf → "find it in  │
 │ malloc  (copy of musl)│                  │          libc.so"     │
 │ ...                   │                  │ INTERP: /lib/ld-musl- │
 └──────────┬────────────┘                  │         armhf.so.1    │
            │ ① kernel loads it, runs it    └──────────┬────────────┘
            ▼                                          │ ① kernel reads INTERP,
       "Hello world"                                   │   starts the LOADER first
                                                       ▼
                                            ┌───────────────────────┐
                                            │ ② loader (in rootfs)  │  missing? →
                                            │   finds libc.so,      │  "./hello-dyn:
                                            │   links printf,       │   not found"
                                            │   jumps to main()     │
                                            └──────────┬────────────┘
                                                       ▼
                                                  "Hello world"
```

**How to read it:** a static binary is a **packed lunch box**: everything is inside. A dynamic binary is a **shopping list**: before it runs, someone (the loader) must go and fetch the libraries from the rootfs. On an empty rootfs there is no loader, so the kernel says `not found`, even though `hello-dyn` itself is there. It's the *loader* that is not found.

- The "not found" comes from the missing **loader** (the program in the ELF's `PT_INTERP`, see `readelf -l hello`). For musl hard-float it should be `/lib/ld-musl-armhf.so.1` (**verify** on your own dynamic binary in practice 12.c).
- Your `toolchain/hello` is **static**: that is why it runs on an empty rootfs or in `qemu-arm` without `-L`.

## 6. ABI and floating point

The **ABI** (Application Binary Interface) defines the **calling conventions** (how arguments, return values and system calls are passed) and **structure layout** (alignment…). All binaries of a system normally use the same ABI, and the kernel must understand it [p. 68].
- ARM 32-bit: two main ABIs, **EABI** and **EABIhf** (floats in FPU registers, needs an FPU).
- RISC-V: `ilp32`, `ilp32f`, `ilp32d`, `lp64`, `lp64f`, `lp64d`.

**Floating point** [p. 69]: all ARMv7-A and ARMv8-A cores have an FPU (RISC-V: with the F extension); some older ARMv4/v5 or small RISC-V cores do not. Without an FPU you either generate hard-float code and let the **kernel emulate** the instructions (very slow), or generate **soft-float** code that calls a library. Several FPU variants exist (ARM: VFPv3, VFPv3-D16, VFPv4…). **The choice is made when the toolchain is configured.**

On ARM32, GCC's `-mfloat-abi=` has three values:

| `-mfloat-abi=` | FPU instructions? | Float arguments passed in | Compatible with |
| --- | --- | --- | --- |
| `soft` | no (math done in software) | integer registers | softfp |
| `softfp` | yes | integer registers | soft |
| `hard` (yours, `hf`) | yes | **VFP registers** (faster) | hard only |

Example: calling `y = sqrt(2.0);`

```
                 CPU registers used to pass the value 2.0      who computes sqrt
 ─────────────────────────────────────────────────────────────────────────────────
 soft     ┌────┬────┐                                          integer code
          │ r0 │ r1 │  2.0 split in 2 integer regs             (slow, no FPU)
          └────┴────┘
 softfp   ┌────┬────┐                                          FPU instructions
          │ r0 │ r1 │  same place as soft  ──► copied to d0    (fast math, but
          └────┴────┘                                          extra copies)
 hard     ┌──────────┐                                         FPU instructions
          │    d0    │  directly in the FPU register           (fastest)
          └──────────┘
```

**How to read it:** the question is only **"in which drawer do I put the 2.0?"**. soft and softfp use the same drawer (`r0`/`r1`), so they can work together. hard uses a different drawer (`d0`). If a hard-float program calls a softfp library, the library looks in `r0`/`r1`, finds garbage, and computes the wrong thing. That's why the linker refuses to mix them.

- **🔧 Yours:** the AM3358 has a **VFPv3** FPU, so hard float is the fast choice.
- You **cannot mix** hard-float and soft/softfp objects or libraries: link errors, or a binary that will not load. The whole system (libc, BusyBox, apps) must use the same ABI.
- If you build for a CPU with features the AM3358 lacks (e.g. ARMv8 instructions): **Illegal instruction** at run time.

## 7. Running ARM code on the PC: QEMU

**Why `./hello` on x86 says `Exec format error`:** the kernel's `execve()` reads the ELF header, sees `Machine: ARM`, and has no handler for it. The file is fine; the CPU is wrong.
(Exception: if `qemu-user-static` registered itself in `binfmt_misc`, the kernel hands ARM binaries to QEMU and `./hello` just works. Check `ls /proc/sys/fs/binfmt_misc/`.)

Follow one `printf("hi")` through each mode. Each `printf` ends in a `write()` **syscall**: that's where the two modes differ.

```
 qemu-arm  (USER mode)                       qemu-system-arm  (SYSTEM mode)
 "emulate one ARM program"                   "emulate a whole ARM computer"

 ┌─────────────────────────────┐             ┌─────────────────────────────────┐
 │ hello (ARM)                 │             │ hello (ARM)                     │
 │  ① printf → write() syscall │             │  ① printf → write() syscall     │
 └──────────────┬──────────────┘             └──────────────┬──────────────────┘
                ▼                                           ▼
 ┌─────────────────────────────┐             ┌─────────────────────────────────┐
 │ qemu-arm                    │             │ ② YOUR ARM Linux kernel         │
 │  ② translates ARM → x86     │             │    handles write()  ◄── a T3    │
 │  ③ passes write() to ───┐   │             │    custom syscall lives HERE    │
 └─────────────────────────┼───┘             └──────────────┬──────────────────┘
                           ▼                                ▼
 ┌─────────────────────────────┐             ┌─────────────────────────────────┐
 │ ④ YOUR PC's x86 kernel      │             │ ③ fake hardware: ARM CPU, RAM,  │
 │    prints "hi"              │             │    UART  → prints "hi"          │
 └─────────────────────────────┘             │    (all inside qemu-system-arm) │
                                             └──────────────┬──────────────────┘
                                                            ▼
                                             ┌─────────────────────────────────┐
                                             │ ④ YOUR PC's x86 kernel          │
                                             │    (only runs QEMU itself)      │
                                             └─────────────────────────────────┘
  needs: just the binary                      needs: a kernel (+ dtb, rootfs)
  use for: quick tests of user programs       use for: kernel, boot, drivers, syscalls
```

**How to read it:** look at **who answers the syscall** (box with "handles write()").
In user mode it's your **PC's kernel** (left, step ④). In system mode it's **your own ARM kernel** (right, step ②).
So if you add a new syscall to your ARM kernel, only the right side can ever see it.

- **Key consequence for T3:** a custom syscall lives in *your* ARM kernel. `qemu-arm` uses the host kernel, so it **cannot** test it. Use `qemu-system-arm` (or the board).

## 8. Getting a toolchain, and the crosstool-ng workflow

### 8.1 Three ways [p. 72–78]

| Way | Pros | Cons |
| --- | --- | --- |
| **Build it by hand** | you learn everything | hard: many components and configuration choices, combinations that don't work |
| **Download a pre-compiled one** (distribution package `gcc-arm-linux-gnueabihf`, toolchains.bootlin.com, ARM's own toolchains) | simplest | can't fine-tune; check CPU, endianness, C library, versions, kernel headers, ABI, float |
| **Use a build tool**: **crosstool-ng**, **Buildroot** (`make sdk`), PTXdist, **Yocto/OpenEmbedded** | easy like pre-compiled, but configurable; rebuild to fix a bug; includes known patches | build time (hours) |

Library support differs: crosstool-ng and Buildroot support glibc, uClibc-ng and musl; Yocto supports glibc and musl only [p. 77–78].

### 8.2 crosstool-ng setup [p. 79–83]
```
git clone https://github.com/crosstool-ng/crosstool-ng.git
cd crosstool-ng && git checkout crosstool-ng-1.28.0   # a known stable version
./bootstrap                                           # needed when fetched from Git
./configure --enable-local && make                    # builds the ct-ng tool, not a toolchain
```
- Configuration uses **kconfig** (like the kernel), saved in `.config`.
- **If you load no sample, the default is a bare-metal toolchain for the Alpha CPU!** Always start from a sample.
- `ct-ng build` downloads everything and builds the components in the right order. Results go to `$HOME/x-tools/` by default.

### 8.3 The workflow

```
 ct-ng list-samples              # ready-made configs
 ct-ng <sample>                  # start from one (Bootlin lab: an arm-cortex_a8 sample; check the lab PDF)
 ct-ng menuconfig                # adjust options (below), saved in .config
 ct-ng build    (or build.N)     # N = parallel jobs. Output: ~/x-tools/<tuple>/
```

**Key menuconfig choices (yours):**

| Menu | Option | Your value |
| --- | --- | --- |
| Paths and misc | Install prefix | `~/x-tools/${CT_TARGET}` |
| Paths and misc | Save intermediate steps | **on** (lets you `RESTART=`) |
| Target options | Architecture / ABI | ARM, EABI |
| Target options | CPU / FPU / float | `cortex-a8` / `vfpv3` / hardware (hard) |
| Toolchain options | Tuple's vendor string | `training` |
| Operating system | Linux kernel headers | 6.6 |
| C-library | C library | musl |
| C compiler | GCC version | 15.2 |

**Build order (simplified).** The general manual process is [p. 72]: build GCC's dependencies (GMP, MPFR, ISL) → binutils → a bare-metal **first-stage GCC** → extract the kernel headers → build the C library with the first-stage GCC → build the **final GCC** for Linux + that C library. The diagram below shows the same idea for your build:

```
  ① kernel headers   copied into the sysroot        "what syscalls exist"
        │
  ② binutils         as, ld for ARM                 "can assemble + link ARM"
        │
  ③ core GCC         C compiler, NO libc yet        "can compile, but not printf"
        │               │
        │               └── used only to build ──┐
        ▼                                        ▼
  ④ musl             libc compiled with ③,   ◄───┘   "printf now exists, for ARM"
        │            uses headers from ①
        ▼
  ⑤ final GCC        full compiler, linked       "complete toolchain"
     (cc_for_host)   against musl from ④
```

**How to read it:** it's a **chicken-and-egg** problem. A full compiler needs a libc, and a libc needs a compiler. ct-ng breaks the loop by building a **small temporary compiler** (③), using it **once** to build musl (④), then building the **real compiler** (⑤). Your 22 Nov crash happened inside a GCC build step; you restarted at ⑤ (`RESTART=cc_for_host`).

### Case study: your 22 Nov crash

Run 1 (`-j17`) died in "Building gcc" with no ct-ng error message and a broken log tail. Most likely **out of memory** or a frozen machine. *This is a guess, not confirmed.* You resumed with saved steps (`ct-ng build.8 RESTART=cc_for_host`, success 23 Nov 01:21).

- Each parallel GCC job can use a lot of RAM: more jobs = faster, but more RAM.
- To confirm an OOM next time: `dmesg | grep -i -E 'oom|killed'` or `journalctl -k -b -1 | grep -i oom` right after the crash.
- Fix: fewer jobs (`build.4`), close other programs, add swap; resume with `RESTART=<step>` instead of starting from zero (`ct-ng list-steps`).

## 9. Using the toolchain: PATH, CROSS_COMPILE, ARCH

```bash
export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH   # find the tools
export CROSS_COMPILE=arm-training-linux-musleabihf-                  # prefix, trailing dash!
export ARCH=arm                                                      # for the kernel (Section 4)
```

What `make` does with the prefix:

```
   CROSS_COMPILE = "arm-training-linux-musleabihf-"
                                                 + "gcc"     → arm-training-linux-musleabihf-gcc
                                                 + "ld"      → arm-training-linux-musleabihf-ld
                                                 + "objcopy" → arm-training-linux-musleabihf-objcopy
                         │
                         ▼  shell searches each folder in PATH, left to right
   PATH = ~/x-tools/arm-training-linux-musleabihf/bin : /usr/local/bin : /usr/bin …
          └── found here ✓
```

**How to read it:** two separate jobs. `CROSS_COMPILE` gives the **name** of the tool (it's just text glued in front of `gcc`). `PATH` says **where to look** for that name. Wrong name → "not found". Right name, wrong `PATH` → also "not found". Forget `CROSS_COMPILE` completely → the name is plain `gcc`, which `PATH` finds in `/usr/bin`: your **x86** compiler, silently.

- Makefiles (U-Boot, Linux, BusyBox) build tool names as `$(CROSS_COMPILE)gcc`, `$(CROSS_COMPILE)ld`, `$(CROSS_COMPILE)objcopy` → that is why the **dash** matters.
- `PATH` is per terminal: a new terminal forgets it (put it in `~/.bashrc` or a script).

## 10. Bridge to Section 3 (U-Boot)

1. The toolchain in `PATH` and `CROSS_COMPILE=arm-training-linux-musleabihf-`.
2. Build in the U-Boot source tree, roughly: `make <board>_defconfig` then `make CROSS_COMPILE=…` (**take the exact defconfig and `DEVICE_TREE=` value from the Bootlin lab PDF**; for the BBB it is an AM335x one).
3. U-Boot runs **before any OS**: it is built *freestanding*, without libc. So **musl does not matter for U-Boot**; only the compiler, `cortex-a8` and binutils do. musl matters again in Section 6 (BusyBox).
4. Outputs `MLO` (SPL, runs in SRAM) and `u-boot.img` (runs in DDR): link to the boot chain from Section 0.
5. Host packages U-Boot may need (`bison`, `flex`, `libssl-dev`, `device-tree-compiler`, `swig`, Python dev): the build error tells you which one. **This list is from general experience, check the lab PDF.**
6. Check your result like your `hello`: `file u-boot` → ELF 32-bit ARM.

### Common mistakes (read twice)

| Mistake | What you see | Fix |
| --- | --- | --- |
| Toolchain not in `PATH` | `arm-training-linux-musleabihf-gcc: No such file or directory` | `export PATH=…/bin:$PATH` in this terminal |
| `CROSS_COMPILE` without the final `-` | `arm-training-linux-musleabihfgcc: not found` | End the prefix with `-` |
| Forgot `CROSS_COMPILE` | Build uses x86 `gcc`: errors or x86 output | Pass it on every `make`, or export it |
| Running an ARM binary on x86 | `Exec format error` | `qemu-arm ./hello`, or copy to the board |
| Dynamic binary, no loader in rootfs | `not found` though the file exists | `-static`, or install loader + libs |
| Dynamic binary under `qemu-arm` | loader not found error | `qemu-arm -L $(arm-…-gcc -print-sysroot) ./hello` |
| Mixing hard and soft float | link error about VFP register arguments | Rebuild everything with one ABI |
| Too many parallel jobs | Build dies with no error, log cut | Fewer jobs, check `dmesg` for OOM, `RESTART=` |
| Testing a custom syscall with `qemu-arm` | `ENOSYS` (syscall does not exist) | Use `qemu-system-arm` with your kernel |

---

## 11. Questions — answer by hand, on paper

Write full sentences. **Questions 1 to 10 without looking back at the lesson.**

**Cross-compilation**
1. Define build, host and target. Give the three values for your setup.
2. Why do we cross-compile for the BBB instead of compiling on the board?
3. Decode `arm-training-linux-musleabihf` part by part. Then say which of `arm-none-eabi` and `arm-none-linux-gnueabihf` can build a Linux user-space program, and why.
4. Name the 4 toolchain components and what each one provides. Compare glibc, uClibc-ng and musl in one line each.
5. What is the sysroot, and how do you find yours?

**Compiling and linking**
6. Draw the pipeline from `hello.c` to `hello`. Which `gcc` flag stops after each stage?
7. Why must the kernel headers be the same as or older than the running kernel? What does this mean for Section 4?
8. Give two advantages and one drawback of static linking.
9. A dynamic binary gives `not found` on the board although `ls` shows it. Why? Give two fixes.
10. What does an ABI define? Explain soft, softfp and hard float. Why can't you mix hard and softfp libraries?

**QEMU**
11. Why does `./hello` give `Exec format error` on your PC? When could it run anyway?
12. What does `qemu-arm` emulate, and what does it take from the host?
13. What does `qemu-system-arm` emulate that `qemu-arm` does not?
14. Which one can test your T3 syscall, and why?

**crosstool-ng**
15. Name the three ways to obtain a toolchain, with one advantage each. Then list the 4 crosstool-ng commands from choosing a sample to a built toolchain.
16. Why does crosstool-ng build GCC twice?
17. Your build died at `-j17` with no error message. What do you check, and how do you resume without starting over?

**Bridge to Section 3**
18. Write the export lines you need before building U-Boot, and explain why `CROSS_COMPILE` ends with `-`.
19. Why doesn't U-Boot care that your libc is musl? In which later step does musl matter again?
20. After building U-Boot, which command proves the result is an ARM binary, and which two files go on the SD card?

---

## 12. Hands-on practice — no AI

For each step, write in your notebook: **the command, what it showed, and why.**

**a. Inspect the toolchain.**
```bash
export PATH=$HOME/x-tools/arm-training-linux-musleabihf/bin:$PATH
arm-training-linux-musleabihf-gcc -v 2>&1 | tr ' ' '\n' | grep -E 'with-(cpu|fpu|float)'
ls $(arm-training-linux-musleabihf-gcc -print-sysroot)
grep LINUX_VERSION_CODE $(arm-training-linux-musleabihf-gcc -print-sysroot)/usr/include/linux/version.h
```
→ Convert `LINUX_VERSION_CODE` to a version: code = major×65536 + minor×256 + patch. Do you get 6.6?

**b. Walk the pipeline.**
```bash
cd ~/development/embedded-linux-bbb-labs/toolchain
ls hello.c        # no hello.c? write a 5-line one with printf yourself
arm-training-linux-musleabihf-gcc -E hello.c -o hello.i    # how many lines? why so many?
arm-training-linux-musleabihf-gcc -S hello.c -o hello.s    # find an ARM instruction
arm-training-linux-musleabihf-gcc -c hello.c -o hello.o
file hello.o
```

**c. Static vs dynamic.**
```bash
arm-training-linux-musleabihf-gcc -static hello.c -o hello-static
arm-training-linux-musleabihf-gcc hello.c -o hello-dyn
ls -l hello-static hello-dyn                 # compare sizes
file hello-static hello-dyn
readelf -l hello-dyn | grep interpreter      # which loader? write it down
```

**d. QEMU user mode** (package `qemu-user` or `qemu-user-static`).
```bash
./hello-static                                # on x86: what error? (on your Pop!_OS PC it may just run: see part 7, binfmt_misc)
qemu-arm ./hello-static
qemu-arm ./hello-dyn                          # what fails?
qemu-arm -L $(arm-training-linux-musleabihf-gcc -print-sysroot) ./hello-dyn
ls /proc/sys/fs/binfmt_misc/                  # is qemu-arm registered?
```

**e. Your crash log.** Open `toolchain/build.log.crash-2026-11-22`. Find the last step that started. Fill in the row for it in the mistakes notebook of `progress.md` (cause: "likely OOM, unconfirmed").

**Safety:** don't run `ct-ng build` again in this session. Your toolchain works, and a rebuild takes hours.

---

## 13. Self-check and scoring

Score each objective honestly, then copy the scores into rows 1 and 2 of `progress.md`.

| Level | Meaning |
| --- | --- |
| 0 | I can't do it |
| 1 | I can do it with my notes open |
| 2 | I can do it without notes |
| 3 | I can explain it to someone else and answer their "why" |

| Objective | Score (0–3) |
| --- | --- |
| Build / host / target, why cross-compile | |
| Decode the tuple, 4 components + sysroot | |
| Draw the compile pipeline | |
| Static vs dynamic, diagnose `not found` | |
| Float ABIs | |
| `Exec format error`, qemu-arm vs qemu-system-arm | |
| crosstool-ng workflow + recovery | |
| `PATH` / `CROSS_COMPILE` / `ARCH` for U-Boot | |

**Pass mark for moving to section 3:** questions ≥ 16/20, every objective ≥ 2. Anything at 0 or 1 goes in the "To redo" column of `progress.md`.
