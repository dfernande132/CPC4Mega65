CPC4MEGA65 Changelog
====================

Version 1.6 (build M10002) - not released yet
---------------------------------------------

M10002: loading a Dandanator ROM no longer hangs the CPC at boot. The copy of
a slot from HyperRAM into the cache was cancelled on every cycle, because the
cancel condition only looked at CPC+ cartridges.

**Dandanator ROMs.** A new menu line, "Dandanator", loads the ROM of a CPC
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

Version 1.5 (build M9206) - not released yet
--------------------------------------------

M9206:

**Cartridge pages read from HyperRAM are no longer corrupted.** Pages 16-31 of
big cartridges (and every page of the system cartridge in the "CPC 6128 Plus"
model) are copied from HyperRAM into the page cache in bursts of 64 words.
Vivado put the burst buffer in a block RAM with a registered read, so the
first byte of every burst came from the previous burst. Code read from those
pages was broken: the "CPC 6128 Plus" model hung on its blue and grey screen
and ALCON 2020 froze on a red screen. The buffer is now kept in LUTs.

The last byte of the system cartridge is no longer lost when HyperRAM makes
QNICE wait during the automatic load.

M9205:

**Burnin' Rubber no longer goes black when the race starts.** With the
cartridge's lower ROM moved to `&4000` or `&8000` (RMR2) and switched on, the
MMU still followed the Gate Array's own ROM enable and read RAM at
`&0000-&3FFF` from the wrong address, so the Z80 ran into zeros. In Plus
mode the MMU now ignores the Gate Array ROM enable; the ASIC decides where
the ROMs are.

**F2, F4, F6 and F8 now reach the CPC.** On the MEGA65 they are Shift + F1,
F3, F5 and F7; the core passed them as Shift + f1 (and so on), so the 6128+
menu could only start BASIC. With Shift held, those keys now give the even
CPC keypad keys (f2, f4, f6, f8) without Shift. F2 in the 6128+ menu starts
Burnin' Rubber.

M9204:

**The CPC+ cartridges no longer see every key pressed.** The sound chip (AY)
came out of reset with register 7 at `FF`, which makes its keyboard port an
output; reading the keyboard then gave `00`, every key and joystick button
held. The CPC firmware sets register 7 before it reads the keyboard, but
cartridge games read it straight away: Pang stopped its intro after the "P"
because it saw a button pressed. Register 7 now resets to 0 like on the real
chip (all registers to 0); the sound stays silent because the volumes are 0
too. The IM 2 vector is now only put on the bus in a real interrupt
acknowledge (M1 + IORQ without a memory read).

M9203:

**M9203 adds the `CPC 6128 Plus` model.** Choosing it in the `Model`
submenu boots a 6128+ from its system cartridge, which the core loads at
power-on from `/cpc4mega65/system_plus.cpr` if the file is there. Disc and
tape work as on any other model. A game cartridge loaded from the menu takes
over while it is loaded, and unloading it goes back to the system cartridge.
Leaving the model brings BASIC and AMSDOS back. The system cartridge has its
own 256 KB of HyperRAM; game cartridge files can be up to 768 KB.

M9202:

**M9202 fixes the CPC+ interrupts from M9201,** where no game improved and
Pang got worse.

- DCSR (`&6C0F`) bit 7 now says whether the last interrupt acknowledge was
  the raster one, and keeps that until the next one (power-on value 1). In
  M9201 it showed the raster request itself, which the acknowledge had
  already cleared. Interrupt handlers read it after the acknowledge, so they
  took every raster interrupt for a DMA one.
- The programmable raster interrupt now fires at the start of HSYNC, not at
  its end.
- Two-button joysticks: an original CPC/CPC+ joystick has button 1 on pin 7,
  which is +5 V on the MEGA65 (pressing it shorts +5 V to ground). Its
  button 2 (pin 6) reads as fire 2 (`JOY(0)` = 16), as on a real CPC.

M9201:

**CPC+ sprites, interrupts and DMA sound (Milestone 9, phases 2 and 3),
and a second joystick button.** Written before synthesis and hardware
testing: it describes what the code does.

- Hardware sprites: 16 sprites of 16x16 pixels in 15 colours, with x1/x2/x4
  zoom in each direction. In front of the screen, behind the border, sprite
  0 on top. Sprite RAM (`&4000-&4FFF`) and sprite positions can be read back.
- Programmable raster interrupt (`&6800`), interrupt vector for IM 2
  (`&6805`) and the DMA interrupts, with DCSR (`&6C0F`).
- Split screen (`&6801-&6803`) and fine scrolling (`&6804`): horizontal by
  mode 2 pixels, vertical by lines, and the border mask over the first 16
  pixels.
- DMA sound: the three channels read one instruction per line and write
  the AY registers directly (LOAD, PAUSE, REPEAT/LOOP, INT, STOP).
- Joystick buttons 2 and 3 on the POTX and POTY lines (pins 9 and 5), for
  two-button joysticks wired the C64 way (the button connects the POT line
  to +5 V). The idle level is learned at power-on. A pad that only grounds
  the line (Sega style) may not be seen, because the POT inputs are
  analogue. A mouse or paddle in the port
  would give false presses.
- Analogue joystick inputs (`&6808-&680F`) read as "nothing connected".
- Build check: synthesis stops if the QNICE firmware ROM comes out empty.
- Code: `CORE/vhdl/cpc_plus_spr.vhd` and `cpc_plus_dma.vhd` (new, written
  from the public ASIC specification), `cpc_plus.vhd`, and small changes in
  the submodule (CRTC split screen and counters, Gate Array display flag,
  AY DMA write port, interrupt masking and vertical scroll in the
  motherboard). New testbench `CORE/sim/tb_cpc_plus2.vhd`.

Version 1.5 (build M9102) - not released yet
--------------------------------------------

**Cartridges up to 512 KB (Milestone 9, phase 1).** Written before
synthesis and hardware testing.

- Cartridges with pages 16-31 now work (new games such as Alcon and
  Scramble are 512 KB). The whole `.CPR` file goes to HyperRAM, from 7 MB
  up, and the 16 slots of the expansion ROM BRAM act as a page cache.
  Pages 0-15 are copied to their slot while the file loads, so cartridges
  up to 256 KB never miss. A page that is not in the cache stops the Z80
  for about 0.35 ms while 16 KB are copied from HyperRAM; the slot to
  reuse is picked in turn, skipping the pages mapped as lower and upper ROM.
- Pages 16-31 that the cartridge does not have read as pages 0-15.
- The tape now has 3 MB of HyperRAM instead of 4 MB (still far more than
  any CPC tape). Tape and cartridge share the core's HyperRAM port through
  an arbiter.
- Code: `CORE/vhdl/cpc_cart.vhd` (new: loader, page directory and cache
  fill), the cache in `cpc_plus.vhd`, and a `plus_wait` input on the
  submodule's motherboard. New testbench `CORE/sim/tb_cpc_cart.vhd`.

Version 1.5 (build M9101) - not released yet
--------------------------------------------

**CPC 6128+ cartridges (Milestone 9, phase 1).** Written before synthesis
and hardware testing: it describes what the code does.

- New `Cartridge` line in the main menu: loads a CPC+ cartridge (`.CPR`).
  While a cartridge is loaded the machine is a 6128+: no internal ROMs, the
  lower and upper ROMs come from the cartridge pages, and the CPC resets.
  Space on the line unloads it and the menu model comes back.
- Cartridges up to 256 KB (pages 0-15; every official cartridge and the
  system cartridge are 128 KB). They share the 256 KB BRAM of the expansion
  ROMs, so loading one drops ROMs 1-15 until the next power-on; BASIC and
  AMSDOS come back by themselves on unload. No extra BRAM.
- Plus ASIC basics: the unlock sequence, the cartridge MMU (ROM select
  `&80-&9F`, RMR2 for the lower ROM at `&0000`/`&4000`/`&8000`), the ASIC
  register page at `&4000` with the 12-bit palette (`&6400-&643F`), and
  Gate Array colour writes translated to the 12-bit palette.
- Not yet: hardware sprites, split screen, soft scroll, programmable
  interrupts (phase 2), DMA sound (phase 3), GX4000 and 464+ (phase 4).
- `tools/make_plus_cpr.py` builds a system cartridge from separate ROMs
  (OS v4, BASIC 1.1 Plus, AMSDOS).
- The menu grows to 71 lines: the release needs a new 71-byte `m2mcfg`.
- Code: `CORE/vhdl/cpc_plus.vhd` (new), the cartridge loader in
  `cpc_roms.vhd`, and two small changes in the submodule's Gate Array
  (identity inks in Plus mode and the pen output). `CORE/plus/asic_unlock.v`
  is copied from renaudguerin's Plus/GX4000 MiSTer fork (GPL).

Version 1.5 (build M8001) - not released yet
--------------------------------------------

**CPC 464 and 664.** Milestone 8, the first half of version 1.5. Written
before synthesis and hardware testing: it describes what the code does.

- New `Model` submenu: `CPC 6128` (default), `CPC 664`, `CPC 464` and
  `CPC 464+DDI-1` (a 464 with its disc interface, so with AMSDOS). Changing
  the model resets the CPC.
- The 464 and 664 have 64 KB of RAM: the MMU ignores the 128 KB banking
  writes, as on the real machines.
- Their ROMs are optional files in `/cpc4mega65/`, loaded at power-on:
  `os464.rom` + `basic464.rom` (OS and BASIC 1.0) and `os664.rom` +
  `basic664.rom`. A missing file is replaced by the 6128 one. AMSDOS is the
  same `amsdos.rom` for every model that has a drive. They take 16 RAMB36.
- Snapshots switch model on their own: byte `0x6D` of a version 2 or 3
  `.SNA` (0 = 464, 1 = 664, 2 = 6128), and any snapshot with more than 64 KB
  runs as a 6128, as in the MiSTer core. The next reset goes back to the menu
  model. 464 snapshots such as Donkey Kong or 1942 no longer need the 464
  ROMs loaded by hand.
- An OS or BASIC loaded from the `ROMs` submenu still wins over the model's
  own, on any model.
- The menu grows to 70 lines: the `m2mcfg` of 1.4 is ignored and the release
  needs its new 70-byte `m2mcfg`.

Version 1.4 (build M7002) - not released yet
--------------------------------------------

**Expansion ROMs, cassette tapes and snapshots.** Milestones 6 and 7. This
entry is written before the first synthesis and hardware test; it describes
what the code does, not what has been verified on a MEGA65.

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

See `doc/MANUAL-roms-tape-snapshots.md`.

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

