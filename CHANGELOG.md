CPC4MEGA65 Changelog
====================

Version 1.7 (build M17003)
--------------------------

**Fixes from a full code review of 1.6, the whole CPC keyboard, and one user's
manual.** Tested on MEGA65 hardware; the DMA `REPEAT` count was measured on a
real 6128 Plus. Both boards (R6 and R3) meet timing with Vivado's default
strategy.

### CPC+
- DMA `REPEAT n` now runs its block n times, as on a real 6128 Plus (it ran n+1).
- Sprite coordinates are signed: X has 10 bits and Y 9, so sprites can enter
  from the left and top edges.
- The ASIC register page stays open when the ASIC is locked again.
- The ASIC unlock sequence detector is now the core's own VHDL
  (`cpc_plus_unlock.vhd`).

### Cartridges and Dandanator
- CPC+ cartridges and Dandanator ROMs share one page cache (`page_cache.vhd`).
  Pages past the end of a small file now repeat the file, as on the real
  hardware: a 128 KB cartridge mirrors pages 0-7, and a small Dandanator ROM no
  longer shows leftovers of the previous one.
- While a cartridge or Dandanator ROM is loaded, loading an expansion ROM is
  refused with "Unload the cartridge first". Before, it overwrote part of the
  cache.

### Tapes
- `.CDT` files are limited to 3 MB, so a large tape can no longer overwrite the
  cartridge and Dandanator data in HyperRAM.

### Disk controller (u765)
- Several status and result details of the uPD765 fixed: D0B/D1B until SENSE
  INTERRUPT STATUS, EDSK sector sizes, the head bit with MT (multi-track) also for
  images, the write buffer on reset.

### Keyboard
- `COPY` is on ALT and `CLR` on CLR HOME. `f0` is on F11 and `f.` on F13.
- The MEGA65 `=`, `+`, `*` and `£` keys give their symbol directly. On the CPC they are
  SHIFT with `-`, `;`, `:` and `^`, and those combinations still work.
- SHIFT + `:` and `;` give `[` and `]`, MEGA + `:` and `;` give `{` and `}`, MEGA + `/`
  gives `\`, MEGA + `7` gives `` ` `` and SHIFT + `↑` gives `|` (SHIFT + `@` still does too).
  MEGA + RETURN is the small keypad Enter (CTRL + small Enter types `RUN"`).
  Every CPC key and symbol can now be typed.

### Documentation
- One user's manual, `doc/GETTING-STARTED.md`, replaces the three guides
  (`MANUAL-floppy.md` and `MANUAL-roms-tape-snapshots.md` are gone; their content is in it).

### Build
- `CORE/build_release.ps1` builds a release in one command, with timing,
  utilization, CDC and methodology reports.
- The OSD menu is checked against its heap and its `C_MENU_*` indexes before
  each build (`heap_check.py`).
- A full-system Verilator simulation is back in `CORE/sim/fullsys`.

Version 1.6 (build M10004)
--------------------------

**Dandanator ROMs, and Sonic the Hedgehog on the CPC+.** Tested on MEGA65
hardware with Los Amores de Brunilda and The Sword of Ianna (512 KB each)
and with the Sonic the Hedgehog cartridge. Both boards meet timing (R6 and
R3; the R6 build uses Vivado's Performance_Explore implementation, now
`build_core.tcl -tclargs Performance_Explore`). Build M10004 is the M10003
code, tested on hardware, with "V1.6" in the last line of the menu (M10003
still said "V1.5"), the build strategy as a script argument, and the credits
and licenses of every piece in `AUTHORS`.

### CPC+ fixes (M10003)

Sonic the Hedgehog showed a corrupt title screen and then went black. Three
bugs in the CPC+ ASIC were behind it:

- A DMA `PAUSE n` instruction waited n+1 lines instead of n.
- The DMA opcode bits 14:12 were decoded as one exclusive choice; they are
  independent flags that can be combined in one instruction.
- The vertical soft scroll (`SSCR` bits 6:4) did not advance the CRTC
  character row. In Plus mode the CRTC start address (R12/R13) is now also
  reloaded only at the start of a frame, as on the CRTC type 3.

### Dandanator

A new menu line, "Dandanator", loads the ROM of a CPC
Dandanator Mini (`.ROM` or `.BIN`, up to 512 KB: 32 slots of 16 KB), like the
MiSTer core does. The CPC resets and boots the Dandanator menu from slot 0.
The Dandanator logic follows the original CPLD (revision 1.8, the same file
MiSTer uses): commands are three or more `FD` prefixes followed by
`LD (IY+n),A/B/C`, and slots can be mapped at `&0000`/`&8000` (zone 0) and
`&4000`/`&C000` (zone 1).

The ROM is kept in HyperRAM and the 16 expansion ROM banks act as a cache of
16 slots, as with the CPC+ cartridges. The first read of a slot that is not
in the cache stops the Z80 for about 0.35 ms while the slot is copied.
Loading a Dandanator ROM removes expansion ROMs 1-6 and 8-15 until the next
power-on. BASIC and AMSDOS keep working, because they are read from their
default copies. A Dandanator ROM and a CPC+ cartridge cannot be loaded at the
same time: loading one unloads the other. Space on the "Dandanator" line
unloads it.

Writing to the Dandanator EEPROM is not supported: the ROM is read-only.

The "Dandanator" line takes the place of the empty line under "Cartridge",
so the menu keeps its 71 lines and the v1.5 configuration file still works.

Version 1.5 (build M9206)
-------------------------

**CPC 464 and 664, and the CPC 6128+ with its cartridges.** Milestones 8 and
9. Tested on MEGA65 hardware: the 464, 664 and 6128 models, the
`CPC 6128 Plus` model, and the cartridges Burnin' Rubber, Pang, Tintin on
the Moon, Scramble and ALCON 2020 (512 KB). Both boards meet timing (R6 and
R3).

### Models (Milestone 8)

- New `Model` submenu: `CPC 6128` (default), `CPC 664`, `CPC 464`,
  `CPC 464+DDI-1` (a 464 with its disc interface, so with AMSDOS) and
  `CPC 6128 Plus`. Changing the model resets the CPC.
- The 464 and 664 have 64 KB of RAM: the MMU ignores the 128 KB banking
  writes, as on the real machines.
- Their ROMs are optional files in `/cpc4mega65/`, loaded at power-on:
  `os464.rom` + `basic464.rom` (OS and BASIC 1.0) and `os664.rom` +
  `basic664.rom`. A missing file is replaced by the 6128 one. AMSDOS is the
  same `amsdos.rom` for every model that has a drive.
- Snapshots switch model on their own: byte `0x6D` of a version 2 or 3
  `.SNA` (0 = 464, 1 = 664, 2 = 6128), and any snapshot with more than 64 KB
  runs as a 6128, as in the MiSTer core. The next reset goes back to the menu
  model. 464 snapshots such as Donkey Kong or 1942 no longer need the 464
  ROMs loaded by hand.
- An OS or BASIC loaded from the `ROMs` submenu still wins over the model's
  own, on any model.

### CPC 6128+ and cartridges (Milestone 9)

- New `Cartridge` line in the main menu: loads a CPC+ cartridge (`.CPR`).
  While a cartridge is loaded the machine is a 6128+ running from it; Space
  on the line unloads it and the menu model comes back.
- Cartridges up to 768 KB. The whole file goes to HyperRAM and the 16 slots
  of the expansion ROM memory act as a page cache, so loading a cartridge
  drops ROMs 1-15 until the next power-on (BASIC and AMSDOS come back by
  themselves). Cartridges up to 256 KB never wait; on bigger ones the CPC
  pauses for about a third of a millisecond the first time a page that is
  not held is used.
- `CPC 6128 Plus` model: boots a 6128+ from its system cartridge, which the
  core loads at power-on from `/cpc4mega65/system_plus.cpr`. The F1/F2 menu
  starts BASIC 1.1 or Burnin' Rubber; disc and tape work as on any other
  model. A game cartridge takes over while it is loaded. Without the file the
  model is a plain 6128.
- Plus ASIC: unlock sequence, cartridge ROM mapping (RMR2), the 4096-colour
  palette, 16 hardware sprites with zoom, split screen, fine scrolling,
  programmable raster interrupt, IM 2 vector and DMA sound on the three AY
  channels.
- On the MEGA65, F2, F4, F6 and F8 are Shift + F1, F3, F5 and F7; they now
  reach the CPC as f2, f4, f6 and f8 (F2 in the 6128+ menu starts Burnin'
  Rubber).
- `tools/make_plus_cpr.py` builds a cartridge from separate ROMs.
- Not modelled: the GX4000 and the 464+ as separate machines (their
  cartridges run on the 6128+), the analogue joystick inputs.

### Joysticks

- A second fire button is read from pin 9 (POTX) and a third from pin 5
  (POTY): Sega Master System / Mega Drive pads give fire 1 and fire 2
  (`JOY(0)` = 16 and 32). The idle level is learned at power-on.
- The README warns against plugging original Amstrad joysticks into the
  MEGA65: their button 1 shorts +5 V to ground there.

### Fixes found while testing the CPC+

- The sound chip came out of reset with its keyboard port set as an output,
  so cartridges that read the keyboard before setting it up saw every key
  pressed (Pang stopped after the "P").
- With the cartridge's lower ROM moved by RMR2, RAM at `&0000-&3FFF` was read
  from the wrong address (Burnin' Rubber went black when the race started).
- DCSR bit 7 now holds the type of the last interrupt acknowledge, so raster
  interrupts are no longer taken for DMA ones.
- Pages read from HyperRAM had the first byte of every 64-word burst wrong:
  Vivado had put the burst buffer in a block RAM. ALCON froze on a red screen
  and the `CPC 6128 Plus` model hung at power-on.
- The last byte of the system cartridge is no longer lost during the
  automatic load.

### Settings and build

- The menu grows to 71 lines: the `m2mcfg` of 1.4 is ignored and the release
  includes a new 71-byte `m2mcfg`.
- The tape now has 3 MB of HyperRAM (4 to 7 MB); cartridges use 7 to 8 MB.
- Build check: synthesis stops if the QNICE firmware ROM comes out empty.
- New testbenches: `tb_cpc_cart`, `tb_cpc_cart_chain`, `tb_cpc_plus`,
  `tb_cpc_plus2`.

Version 1.4 (build M7002)
-------------------------

**Expansion ROMs, cassette tapes and snapshots.** Milestones 6 and 7. Tested
on MEGA65 hardware: expansion ROMs, tapes, snapshots and removing loaded files from
the menu. Both boards meet timing (R6 and R3).

### ROMs (Milestone 6, issue #1)

- New `ROMs` submenu: the lower ROM (`OS`) and the 16 upper ROM banks can be
  loaded from the SD card (`.ROM` or `.BIN`, up to 16 KB; a 128-byte AMSDOS
  header is detected and skipped). The CPC resets after each load.
- Every loaded bank is declared in the MMU's `rom_map`, so the CPC finds it at
  boot and its RSX commands work.
- Optional `/cpc4mega65/rom01.rom` ... `rom15.rom` (not 07) are loaded at every
  power-on. The three mandatory ROMs are unchanged.
- The 16 upper banks live in one 256 KB BRAM (64 RAMB36), the OS in its own
  16 KB. The previous BASIC and AMSDOS BRAMs are gone.

### Tape (Milestone 7)

- `Tape:` loads a `.CDT`/`.TZX` (up to 4 MB; 3 MB from M9102) into HyperRAM. MiSTer's
  `tzxplayer` plays it into the PPI, driven by the CPC's own motor relay.
  `|TAPE` then `RUN"` loads it.
- `Tape sound` (on by default) mixes the tape signal into the audio.
- The tape rewinds on every CPC reset and when a new tape is loaded.
- First user of the core's HyperRAM port.

### Snapshots (Milestone 7)

- `Snapshot:` loads a `.SNA` (versions 1, 2 and 3, including the RLE-compressed
  `MEM0`/`MEM1` blocks of version 3) straight into the CPC's RAM and chips,
  using the motherboard's `sna_*` ports, and continues from it.

### Removing what was loaded (build M7002)

- Space on a `Tape:`, `Snapshot:` or ROM line that shows a file name removes
  it and the line shows `<Load>` again (requested during the first hardware
  test of M7001). Return still opens the file browser.
- Removing a ROM resets the CPC. `OS`, `ROM 0` and `ROM 7` go back to the
  6128 ROMs loaded at power-on (a shadow copy of each is kept in BRAM, 48 KB);
  a failed load in those slots also keeps the 6128 ROM. Free banks become
  empty.
- Removing the tape stops and rewinds it. Removing a snapshot only clears the
  name.

### Menu and settings

- Menu: `Tape:` and `Snapshot:` in the main menu, `ROMs` submenu, `Tape
  sound`. 61 lines: **settings files from earlier versions are ignored**; the
  release needs a new `m2mcfg`.
- The file browser only lists the files each line can use: `.DSK` for drives,
  `.CDT`/`.TZX` for the tape, `.SNA` for snapshots, `.ROM`/`.BIN` for ROMs.
- Firmware: the menu heap grows from 1280 to 2048 words (19 menu lines now
  load files, each with its own name buffer); the file browser's heap shrinks
  by the same amount.

### Unchanged

- The real-time floppy drive of 1.2 is untouched: its reset, its controller and
  its menu entries work as before (the entries moved down two lines).

See the manual, `doc/GETTING-STARTED.md`.

Version 1.2 (build M5105)
-------------------------

**The MEGA65's internal floppy drive is now a real-time CPC drive.**

### The drive, sector by sector

Up to 1.0.1 the internal drive worked through a copy in memory: `Read disk
now` read all 40 tracks (about 26 seconds), the CPC used that image, and
changed tracks were written back afterwards, by hand or automatically. All of
that is gone.

Now the emulated uPD765 asks the physical drive for each sector, by its ID,
when the CPC asks for it, and the command waits until that sector has really
been read or written - as on a real CPC. In practice:

- Put a disk in and `CAT` it. There is no pre-read.
- `SAVE` writes to the disk straight away. Nothing is pending, so there is no
  write-back and no "do not eject yet" state.
- Formatting from the CPC itself, with a CPC formatting program, works on
  the physical disk.
- Write protection and an empty drive reach the CPC as they would from a real
  drive, and AMSDOS shows its own messages.

The model is the z486 core's (z486 for MEGA65, by TiwazM), and so is part of
the code: the MFM data separator (`fdd_mfm_rx`, unchanged, with the digital
PLL from sy2002's AExp) and the MFM writer (`fdd_mfm_tx`, plus the
deleted-data mark). `fdc_phys` is based on z486's `fdd_phys`, adapted to the
uPD765. The uPD765's command logic is the MiSTer one, with the changes listed
in `doc/m2m/exceptions.md`. GHDL and xsim testbenches are in `CORE/sim/`. One
of them runs the real `u765.sv` against
a model of the drive, driven by a Z80 that sends commands the way AMSDOS does.

### Menu

- `Read disk now`, `WRITE BACK TO DISK !!` and `Auto write-back` are gone:
  there is nothing to read in advance or write back.
- `FORMAT WHOLE DISK !!` stays, and is now done through the same controller
  path the CPC uses.
- `COPY IMAGE TO DISK !!` stays, rewritten. It formats each track with the
  image's own sector IDs and writes its 512-byte sectors, deleted ones as
  deleted. It no longer reproduces copy protection - see "Known limits".
- `Dump diagnostics` is gone. It dumped the state of the old machinery.
- The version is shown at the bottom of the menu.

### Drive LED

Red while the CPC is using a disk, yellow while the physical drive is only
spinning, white while `FORMAT` or `COPY` writes, and a green, amber or red
flash when they finish. The steady amber of "tracks waiting to be written" no
longer exists.

### Also in this version

- The 1.0.1 RAM fix (128 KB, not 192) is included.
- **VGA: the welcome screen is visible.** While it is on screen the framework
  holds the core in reset, and a CPC in reset produces no video sync, so a VGA
  monitor showed nothing until a key was pressed (HDMI was fine). The core now
  outputs black with standard PAL sync while it is in reset.
- **VGA: the menus have their proper size and place.** The menu overlay on the
  VGA output was clocked at twice the scandoubled pixel rate, so the welcome
  screen and the menus came out at half width, pushed to the left. It now
  runs at the scandoubled pixel rate (32 MHz) as the framework expects. The
  CPC picture itself is unchanged.
- **Drive speed tests read 300 rpm.** CPC Doctor (from RPM by Brice Rive,
  Philippe Depré and Simon Owen) times a read of a sector that does not exist
  (C=0, R=0) with the head on another track. A uPD765 gives "not found" after
  two index pulses. The core also took the foreign cylinder numbers as lost
  steps, recalibrated and searched two more revolutions, so the test read
  150 rpm. It now recalibrates only when the IDs match neither the requested
  cylinder nor the one the head should be on.
- **`HDMI: Zoom-in` shows the whole CPC screen.** The framework's crop had the
  C64's measurements hard-coded, so on the CPC Zoom-in showed only the top-left
  quarter of the screen, stretched (since 1.0). It now keeps the full width and
  the 200 lines of the paper with 4 lines of border above and below: 1.75:1, so
  in 720p it fills a 16:9 screen stretched by less than 2%. It only applies in
  720p; in the 576p modes the cropped picture would come out too tall. A program
  that moves the screen outside the standard paper area loses what falls
  outside those lines while Zoom-in is on.
- The settings file has a new size because the menu changed: **use the
  `m2mcfg` that comes with this release.** With an old one the core starts
  with default settings and does not save them.
- MiSTer2MEGA65 parts: the QNICE submodule moves to `5ccb507` (FAT32 fixes),
  and the HyperRAM placement constraint from M2M's development branch is added
  for R3 and R6. Both are documented in `doc/m2m/exceptions.md`.
- The build scripts no longer contain absolute paths. `build_core_r3.tcl`
  selects the board and runs `build_core.tcl`, instead of being a copy of it.

### Known limits

- **`COPY` does not reproduce copy protection.** Sectors that are not 512
  bytes are left formatted but empty, and sectors that the image records with a
  data error or without a data field are not written. Version 1.0's copier
  did more here, but it was part of the in-memory design that this version
  replaces. A flux-level copier is on the roadmap.
- Hardware testing has been done with standard AMSDOS disks, on an R6. The
  R3 build comes from the same sources but has not been tried on an R3 yet.
- HDMI still runs at exactly 50.000 Hz against the CPC's 50.08 Hz.

Version 1.0.1 (build M4062)
---------------------------

One fix. The core claimed to have **192 KB of RAM instead of 128 KB**, and real
CPC diagnostic software hung when it tested the upper bank. Reported by a user
running CPC Doctor and Amstrad-Diagnostics on the released 1.0.

A 6128 does not decode the bank-select bits of the RAM paging register: its
single 64 KB expansion is mirrored across all eight bank values. The MiSTer core
this port is built on does decode them, because in 6128 mode it is deliberately
a 576 KB machine backed by 8 MB of SDRAM. This port gives it 128 KB and was
truncating the address to fit, which left only the *parity* of the page number
reaching the memory. The result was that expansion bank 1 did not alias onto
bank 0 as it should - it landed on the machine's own base RAM. Diagnostics
counted it as a third 64 KB block, and any program that tested it overwrote
itself while running.

Expansion accesses now all reach the one expansion block, which is what the
hardware does. `.research/tb_rampage.vhd` is a GHDL testbench that checks all
32 page values and fails against the old code.

Nothing else changed: no new features, and the floppy subsystem is untouched.

Version 1.0 (build M4061)
-------------------------

First release. An Amstrad CPC 6128 for the MEGA65, for **R3 and R6**.

### The machine

- Amstrad CPC 6128, 128 KB RAM, PAL video over HDMI and VGA.
- MEGA65-native keyboard mapping. The `|` used by every disk command is
  SHIFT + @, as on a real CPC.
- Two disk drives from `.DSK` / EDSK images on the SD card.
- Joystick, with swappable ports.
- CRT emulation, HDMI aspect ratio and zoom, audio improvement filter.
- Settings are remembered across power cycles - except menu *actions*, which
  are deliberately never restored (see below).
- The three CPC ROMs are loaded from `/cpc4mega65/` and are not included.

### The MEGA65's internal floppy drive as a real CPC drive

This is what makes the port unusual, and all of it is verified against a real
CPC 6128 in both directions.

- **Read** a genuine CPC disk into an image the CPC then uses as a normal
  drive. No file needed on the SD card.
- **Format** a disk in CPC DATA format. A real CPC reports 178 KB free.
- **Copy** a mounted `.DSK` onto a physical disk. A game copied on the MEGA65
  boots on a real CPC.
- **Write back** the tracks the CPC modified, on demand or automatically one
  second after the controller goes quiet.
- The whole source image is validated before the write gate opens once, so a
  disk is either copied or left untouched - never half-overwritten.
- Formats beyond the standard 9x512 DATA layout are supported where they can
  be reproduced exactly: a 10-sector 200 KB Ocean disk (R-Type) copies and
  behaves identically to the original, oddities included. Tracks marked
  unformatted are skipped, which is what "unformatted" means.
- The drive LED reports the outcome: green for success, amber for a bad
  result or an empty drive, red for a refusal, and steady amber while
  modified tracks are still waiting to be written.

### Safety

- **Menu actions are never restored from the settings file.** The framework
  saves every menu bit alike, so a core switched off with `FORMAT` ticked
  would have formatted whatever disk was in the drive at the next power-on.
  Actions are cleared at startup; configuration is kept.
- **Actions untick themselves when the operation ends**, and the drive stops
  immediately rather than waiting for the menu to be reopened.
- Reading with an empty drive does not destroy the mounted image, and ends in
  about a second instead of leaving the motor running.
- A write-protected disk is refused cleanly instead of hanging the core.

### Known limits

- Only the CPC **6128**. No tape yet. The 464, the 664 and tape are on the
  roadmap.
- **`Audio improvements` uses the framework's C64 filter coefficients.** The
  MiSTer Amstrad core defines no audio filter, so there were no correct values
  to copy. It is a harmless low-pass, but it models the wrong machine.
- **The copier reproduces what it can reproduce exactly, and refuses the
  rest** rather than writing a disk that looks finished and is not. That now
  includes sector sizes from 128 to 8192 bytes, tracks of up to ten sectors,
  tracks written without an index mark, and - for copy-protected originals -
  deleted data marks, sectors with no data field, and data CRCs that are
  deliberately wrong. Reproducing those faults *is* copying faithfully:
  correcting them would break the disk. In a test collection of 29 images,
  two are refused: one whose own signature has bit flips, and one with a
  track whose sector headers share a single physical data area, which no
  `.DSK` can describe. The telemetry records which rule was broken.
- Reading a *physical* disk into an image only supports the standard DATA
  format. Serving tracks straight from the disk - which removes the 26-second
  pre-read entirely - is Milestone 5, targeted at version 1.5.

### For the record

Built on MiSTer2MEGA65 V2.0.1 and MiSTer-devel's Amstrad core. Four changes
to shared framework files and three to the MiSTer core were needed, and each
one is documented with its reasoning in `doc/m2m/exceptions.md`.

Two bugs found here were in MiSTer2MEGA65 itself rather than in this core and
have been reported upstream: `FLUSH_CACHE` killing the core when a drive has
no file behind it, and the settings file restoring *action* menu bits at
power-on. A third, a register clobbered in `ROSM_SAVE` that froze the OSD
with two virtual drives, was already fixed in their development branch.

