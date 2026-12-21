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
- **Milestone 6 - Several ROMs** and **Milestone 7 - Tape (`.CDT`) and
  snapshots (`.SNA`).** OS and all 16 upper banks loadable from the menu and
  at power-on, tape played by the MiSTer `tzxplayer` from HyperRAM, `.SNA`
  versions 1-3. ROM files are `.ROM` or `.BIN`, and ROMs are remembered by
  copying them to `/cpc4mega65/romNN.rom`, not through the settings file.
  Answers issue #1. (Version 1.4.)
- **Milestone 8 - CPC 464 and 664** and **Milestone 9 - CPC 6128+.** A
  `Model` submenu (6128, 664, 464, 464+DDI-1, 6128 Plus) with optional
  464/664 ROM files, and the Plus ASIC with `.CPR` cartridges up to 768 KB
  (HyperRAM plus a 16-page cache in the expansion ROM memory), the
  4096-colour palette, hardware sprites, split screen, fine scrolling,
  programmable interrupts and DMA sound. Only the Plus unlock module is
  taken from renaudguerin's fork; the rest was written from the public ASIC
  specification. Second and third joystick buttons on the POT lines.
  (Version 1.5.)
- **Milestone 10 - Dandanator.** The `Dandanator` line loads a CPC
  Dandanator Mini ROM of up to 512 KB. The ROM sits in HyperRAM and the 16
  expansion ROM banks are a cache of its slots, as with the CPC+
  cartridges. The logic is the original CPLD (revision 1.8, the same file
  the MiSTer core uses). Read-only: EEPROM writes are ignored.
  (Version 1.6.)

Next
----

The numbering below is the only current one. `.research/PORTING-PLAN.md` is
the original porting plan and uses an older numbering (tape there is
"Milestone 5", model selection "Milestone 6"); it is kept as history.

### Later

- **GX4000 and 464+ as their own models.** Their cartridges already run on
  the 6128+ (version 1.5), so this only matters for the GX4000's lack of
  keyboard and disc and the 464+'s 64 KB. Low priority.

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
- **PlayCity** is present in the MiSTer core and left out of this port so
  far. Dandanator EEPROM writes (saving to the cartridge) are not supported
  yet.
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
