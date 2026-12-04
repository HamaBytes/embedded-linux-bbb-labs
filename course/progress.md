# Progress tracker — OS of Connected Things

Fill this in **by hand** at the end of every session. Edit the numbers in the charts too: the charts only show what you type. Honest scores beat high scores; the oral will find the gaps anyway.

**Mastery levels:** 0 = can't do it · 1 = with notes · 2 = without notes · 3 = can teach it and answer "why".
**Rule to move on:** questions ≥ 16/20 and every objective ≥ 2.
**Course files:** see `../README.md` for the index. Lessons: `S00-boot-chain.md`, `S01-02-toolchain-qemu.md` (each with its `-answers.md`).

---

## 1. Where I am (the route)

Mark the current section with `👉` and finished ones with `✅`.

```mermaid
flowchart LR
  S0["0 · Boot chain<br/>basics"] --> S1["1 · QEMU<br/>T1"] --> S2["2 · Toolchain<br/>T2"] --> S3["3 · U-Boot<br/>on BBB"]
  S3 --> S4["4 · Kernel<br/>+ device tree"] --> S5["5 · Syscall<br/>T3"] --> S6["6 · BusyBox<br/>rootfs"]
  S6 --> S7["7 · Buildroot<br/>T4"] --> S8["8 · Yocto<br/>T5"] --> S9["9 · Project<br/>report + demo"]
  classDef done fill:#c8e6c9,stroke:#2e7d32;
  classDef now fill:#fff59d,stroke:#f9a825;
  class S1,S2 done;
  class S0 now;
```

> To update: move `class S0 now;` to the section you are on, and add finished sections to the `done` line (e.g. `class S0,S2 done;`). Section 2 is marked done because your toolchain is already built; you still owe its script and questions.

## 2. Section scoreboard

| # | Section | Module link | Date started | Date done | Questions /20 | Avg mastery /3 | Lab deliverable done? | To redo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | What embedded Linux is, boot chain | AA1 | 2026-11-24 | | | | Boot log saved (waits for the board) | |
| 1 | Cross-compilation + QEMU | T1, AA2 | 2026-11-27 | 2026-11-27 | | | `t1/t1-qemu.sh` ✅ (tested, runs under qemu-arm) | |
| 2 | Toolchain in depth | T2, AA2 | 2026-11-22 | | | | Toolchain ✅, script ☐ | |
| 3 | U-Boot on the BBB | AA1, AA7 | | | | | SD card boots | |
| 4 | Kernel + device tree | AA1, AA3 | | | | | Kernel boots via TFTP | |
| 5 | Custom syscall | T3, AA3 | | | | | Patch + test program | |
| 6 | BusyBox rootfs over NFS | AA1 | | | | | Shell on NFS root | |
| 7 | Buildroot | T4, AA5 | | | | | Bootable `sdcard.img` | |
| 8 | Yocto | T5, AA6 | | | | | Image + Hello World | |
| 9 | Project, report, demo | AA7 | | | | | Report + rehearsed demo | |

## 3. Mastery chart (update the numbers)

Replace each `0` with your average mastery (0 to 3) for that section. Decimals are fine (e.g. `1.5`).

```mermaid
xychart-beta
  title "Mastery per section (0 to 3)"
  x-axis ["S0", "S1", "S2", "S3", "S4", "S5", "S6", "S7", "S8", "S9"]
  y-axis "Mastery" 0 --> 3
  bar [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  line [2, 2, 2, 2, 2, 2, 2, 2, 2, 2]
```

The line at 2 is the pass mark. Any bar under the line is a section to revisit before the project demo.

## 4. Module outcomes coverage (what the grade checks)

Score each outcome (0–3) as your sections progress. This is what the oral, report and demo assess.

| Outcome | What it means | Sections that build it | Score /3 | Evidence (file, log, demo) |
| --- | --- | --- | --- | --- |
| AA1 | Describe how an embedded Linux system is built | 0, 3, 4, 6 | | |
| AA2 | Implement an ARM cross toolchain | 1, 2 | | |
| AA3 | Add a custom syscall to Linux | 4, 5 | | |
| AA4 | **Undefined in the syllabus: ask the teacher** | ? | | |
| AA5 | Generate an image with Buildroot | 7 | | |
| AA6 | Build a distro with Yocto | 8 | | |
| AA7 | Deploy, test and validate on ARM | 3, 7, 8, 9 | | |

```mermaid
xychart-beta
  title "Module outcomes (0 to 3)"
  x-axis ["AA1", "AA2", "AA3", "AA5", "AA6", "AA7"]
  y-axis "Score" 0 --> 3
  bar [0, 0, 0, 0, 0, 0]
```

## 5. Schedule (fill your own dates)

Plan with real dates, then move them when life happens. Start the first Yocto build early: it runs for hours.

```mermaid
gantt
  title Study plan (edit the dates)
  dateFormat YYYY-MM-DD
  axisFormat %d %b
  section Foundations
  S0 Boot chain            :s0, 2026-11-24, 1d
  S1 QEMU                  :s1, after s0, 2d
  S2 Toolchain script      :s2, after s1, 1d
  section Board
  S3 U-Boot on BBB         :s3, after s2, 3d
  S4 Kernel + DT           :s4, after s3, 3d
  S5 Syscall               :s5, after s4, 3d
  S6 BusyBox rootfs        :s6, after s5, 2d
  section Build systems
  S7 Buildroot             :s7, after s6, 4d
  Yocto first build (runs alone) :y0, after s6, 2d
  S8 Yocto                 :s8, after s7, 5d
  section Delivery
  S9 Report + demo         :s9, after s8, 4d
```

## 6. Session log

One line per session. Keep it short; it becomes raw material for your report.

| Date | Section | Time spent | What I did | What blocked me | Next step |
| --- | --- | --- | --- | --- | --- |
| 2026-11-24 | 0 | 1h15 | | | |
| 2026-11-27 | 1, 2 | | Section 1 already done by hand on Kali; `t1/t1-qemu.sh` added and tested on Pop!_OS; studied the 1-2 course up to static vs dynamic linking | | Float ABIs, QEMU modes, crosstool-ng, `CROSS_COMPILE`/`PATH`, then the 20 questions |
| | | | | | |
| | | | | | |

## 7. Mistakes notebook

Every error you hit and how you fixed it. This is the most valuable page for the oral.

| Date | Error message / symptom | Cause | Fix | Section |
| --- | --- | --- | --- | --- |
| 2026-11-22 | Toolchain build crashed (see `toolchain/build.log.crash-2026-11-22`); log stops mid-compile of GCC, no clear error line | Likely out of memory with `-j17` while building GCC (unconfirmed: no "Killed" line in the log) | Rebuilt with fewer parallel jobs | 2 |
| 2026-11-27 | ARM `hello` ran natively and printed "Hello world!" instead of "Exec format error" | `qemu-user-binfmt` registers `qemu-arm` in `/proc/sys/fs/binfmt_misc`, so the kernel launches QEMU automatically | Not a bug. To show the real error: `sudo sh -c 'echo 0 > /proc/sys/fs/binfmt_misc/qemu-arm'` | 1 |
| | | | | |
