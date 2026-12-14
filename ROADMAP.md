CPC4MEGA65 Roadmap
==================

What is done, what is next, and - where it matters - *why* something is
ordered the way it is. Nothing here is a promise with a date attached; it is
the order the work is intended to happen in.

Done
----

- **Milestone 1 - Native CPC 6128 boot.** `T80pa` CPU, `ga40010` gate array,
  `UM6845R` CRTC, `YM2149` PSG, `i8255` PPI and the Amstrad MMU, with the
  MiSTer core's SDRAM replaced by FPGA BRAM, a MEGA65-native keyboard matrix
  translator, and PAL video over both HDMI and VGA.
- **Milestone 2 - Disk drives from `.DSK`/EDSK images.** Two virtual drives
  through the `u765` controller and the framework's `vdrives`, with
  persistent saving back to the SD card.
- **Milestone 3 - Joystick**, with swappable ports.
- **Milestone 4 - The MEGA65's internal 3.5" floppy drive as a real CPC
  drive.** MFM data separator, track formatter, whole-disk copier from a
  `.DSK` image, and per-track write-back, manual and automatic. Verified
  against a real CPC 6128 in both directions. (Version 1.0.)
- **Milestone 5 - The drive in real time.** The `u765` asks the physical
  drive for each sector when the CPC needs it, and waits until it has been
  read or written, following the z486 core's model. The 26-second pre-read,
  the in-memory copy, the write-back and the dirty-track map are gone; so
  is the planned "automatic read on insertion", which no longer has anything
  to do. (Version 1.2.)

Next
----

The numbering below is the only current one. `.research/PORTING-PLAN.md` is
the original porting plan and uses an older numbering (tape there is
"Milestone 5", model selection "Milestone 6"); it is kept as history.

### Version 1.4

Implemented, waiting for synthesis and a hardware test (see the 1.4 entry in
`CHANGELOG.md`). Two details differ from the plan below: ROM files are `.ROM`
or `.BIN` (with or without an AMSDOS header), and ROMs are remembered between
power-ons by copying them to `/cpc4mega65/romNN.rom`, not through the settings
file.

- **Milestone 6 - Several ROMs.** The upper ROM banks the 6128 leaves free
  (1-6 and 8-15) can be loaded from the menu with `.ROM` or `.eXX` files, and
  the MMU's `rom_map` declares each loaded bank, so `|HELP` and the ROMs'
  RSX commands work. OS, BASIC and AMSDOS can be replaced too (other
  languages, patched versions). The slots are remembered between power-ons,
  without the settings-file problem with action bits listed under
  "Contributing back". ROMs start in BRAM (14 slots of 16 KB is about 50
  tiles, and about 134 are free); whether they move to HyperRAM is decided
  in Milestone 9, which needs HyperRAM anyway. Answers issue #1.
- **Milestone 7 - Tape (`.CDT`) and snapshots (`.SNA`).** The MiSTer core
  already carries `tzxplayer.vhd`, and `main.vhd` already has the
  motherboard's `tape_*` and `sna_*` ports, tied off. The tape image goes in
  HyperRAM. Snapshots pair naturally with tape because they let a game be
  started without waiting for a load.

### Version 1.5

- **Milestone 8 - CPC 464 and 664.** Today the core is a fixed 6128. Model
  selection means different ROMs (the ROM sets from Milestone 6), 64 KB of
  RAM, and the 464's cassette instead of a disk drive (the tape from
  Milestone 7). That is why it comes after both.
- **Milestone 9 - CPC+ (6128+, 464+) and GX4000.** The Plus ASIC and its
  cartridges. The reference is renaudguerin's Amstrad_MiSTer fork, which
  already runs Plus and GX4000. Only its Plus modules (`rtl/plus/`) are
  ported into this core's fork; the submodule is not rebased onto it, so
  the disk path of Milestones 2-5 stays as it is. Its licence has to be
  confirmed first. In phases:
  1. `.CPR` cartridge, Plus MMU, ASIC unlock and the 12-bit palette. Done
     when the 6128+ boots its cartridge menu. Decided with Dani: cartridges
     up to 512 KB. The file lives in HyperRAM and the expansion ROM BRAM
     is a 16-page cache (HyperRAM is shared with the HDMI scaler and cannot
     serve the Z80 in real time, so a missing page pauses the Z80 while it
     is copied). Builds M9101 (256 KB) and M9102 (512 KB), waiting for the
     hardware test.
  2. ASIC video: hardware sprites, soft scroll, split screen and
     programmable interrupts. Build M9201 (with phase 3 and the second
     joystick button), waiting for the hardware test.
  3. DMA sound. In build M9201.
  4. GX4000 (no keyboard, no disk drive) and 464+.

### Video

- **50.08 Hz on HDMI.** The CPC runs at its authentic 50.08 Hz and the HDMI
  output at exactly 50.000 Hz, so a frame is dropped every 12.5 seconds.
- **Aspect ratio in 720p** (issue #2): check whether the M5105 zoom-in
  already closes it.

### Backlog, no milestone assigned

- **Copying protected originals.** `COPY IMAGE TO DISK` writes 512-byte
  sectors and nothing more. An image only records what a controller
  *returned*, so protected disks need a copier that works on the flux, which
  reads and writes a disk as it is.
- **Dandanator** and **PlayCity** are present in the MiSTer core and left out
  of this port so far.
- **Mouse** (AMX / Kempston).
- **Live status text in the Options menu** while a floppy operation runs.
  Designed and deliberately postponed: the LED already answers "did it work?",
  and adding a second channel that says the same thing is not worth the
  risk to a subsystem that is finally stable.

Deliberately not planned
------------------------

- **RAM beyond 128 KB.** The 6128's 128 KB is what the core models; larger
  expansions are a different machine's worth of work for a small audience.
  Reconsider if someone asks with a concrete use.

Contributing back
-----------------

Three things found during this port belong upstream in MiSTer2MEGA65 rather
than in this repository, and are documented in `doc/m2m/exceptions.md`:

1. `FLUSH_CACHE` kills the core with a fatal error when a drive has no file
   behind it. The guard that should catch it can never fire, because of a
   double indirection in how the file handles are initialised.
2. **The settings file stores action bits exactly like configuration bits.**
   Any core with a destructive action in its menu will execute it at power-on
   if it was saved ticked. This one is not specific to the CPC.
3. A hook that gives the core's own firmware a time slice inside `HANDLE_IO`.
   The framework has hooks for what the *user* does and none for what the
   *core* does; a long-running action needs the second kind.
