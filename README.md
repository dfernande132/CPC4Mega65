Amstrad CPC for MEGA65 (CPC4MEGA65)
===================================

A port of the **Amstrad CPC 6128** to the **MEGA65**, built on top of the
[MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65) (M2M) framework and
based on the
[MiSTer-devel/Amstrad_MiSTer](https://github.com/MiSTer-devel/Amstrad_MiSTer)
core (`T80pa` Z80 CPU, `ga40010` gate array, `UM6845R` CRTC, `YM2149` PSG,
`i8255` PPI, `u765` uPD765 floppy controller).

**Current status: version 1.4, for MEGA65 R3 and R6.**

The CPC 6128 boots end-to-end on real MEGA65 hardware with working keyboard,
video, sound, joystick, two `.DSK` disk drives, `.CDT` tapes, `.SNA` snapshots
and expansion ROMs. What makes this port
unusual is that **the MEGA65's internal 3.5" floppy drive works as a real CPC
drive**. Since version 1.2 it is a drive in the literal sense: the CPC's disk
controller asks it for each sector as it needs it, and every write is on the
disk before the command finishes. There is no pre-read, no copy of the disk in
memory and nothing waiting to be written back - put a disk in and `CAT` it.
The core can also format disks and write `.DSK` images onto them from its own
menu.

See `.research/PORTING-PLAN.md` for the technical plan the port was built
against, and `doc/m2m/exceptions.md` for every change made to the framework and
to the MiSTer core, each with the reasoning behind it.

Screenshots
-----------

Green Beret (Konami, 1986) on real MEGA65 hardware:

![Green Beret on CPC4MEGA65](doc/demopics/cpc4mega65-0.jpeg)

| | |
|---|---|
| ![A real CPC disk catalogued from the MEGA65's internal drive](doc/demopics/cpc4mega65-1.jpeg) | ![CP/M Plus booted from a real disk](doc/demopics/cpc4mega65-2.jpeg) |

On the left, the headline feature: a genuine CPC disk sitting in the MEGA65's
own 3.5" drive, catalogued from BASIC - `Drive A: user 0`, two files, `161K
free`. No `.DSK` file is involved. (The `Syntax error` lines above it are the
`|` character being typed wrong; on a CPC it is SHIFT + @, which is exactly the
sort of thing `GETTING-STARTED.md` exists to tell you.) On the right, CP/M Plus
booting off a real disk - `61K TPA, 2 disc drives`.

Installation
------------

You need the core, three Amstrad ROM files and the settings file, all on the
MEGA65's SD card.

### 1. Flash the core

Download the [latest release](https://github.com/dfernande132/CPC4Mega65/releases/latest)
and take the `.cor` for your board: `CPC4MEGA65-CoreCPC-v1.4_r6.cor` for a
MEGA65 R6 or `..._r3.cor` for an R3/R3A. Copy it to the SD card and flash it
into a free core slot with the MEGA65's core menu (switch the MEGA65 on while
holding **No Scroll**; the MEGA65 User's Guide describes the flashing steps).
The same menu then starts the core from its slot.

### 2. The `/cpc4mega65/` folder

Create a folder called `cpc4mega65` in the root of the SD card. The core reads
everything it needs from there:

| File | Needed? | What it is |
|---|---|---|
| `os6128.rom` | **yes** | CPC 6128 firmware (16 KB) |
| `basic6128.rom` | **yes** | Locomotive BASIC 1.1 (16 KB) |
| `amsdos.rom` | **yes** | AMSDOS, the disk system (16 KB) |
| `m2mcfg` | recommended | settings file, from the same release as the core |
| `rom01.rom` ... `rom15.rom` | optional | expansion ROMs loaded at power-on, one per bank (not `rom07`, that bank is AMSDOS) |

- **The ROMs are not included**: they are Amstrad firmware. They are all on
  the [CPCWiki ROM list](https://www.cpcwiki.eu/index.php/ROM_List). Any
  language works (English, Spanish, French...). Rename the files to exactly
  the names above, in lower case; each must be exactly 16 KB. (ROMs loaded
  from the menu may also carry a 128-byte AMSDOS header.)
- If one of the three mandatory ROMs is missing, the core does not boot and
  names the file it could not find.
- **`m2mcfg`** stores the menu settings. Without it the core works but forgets
  them at every power-off. Always use the one from the same release: its size
  changes with the menu, and a file of the wrong size is ignored (1.4 does not
  use the file of 1.2).

### 3. Your software

`.DSK` disks, `.CDT` tapes, `.SNA` snapshots and other `.ROM` files can be
anywhere on the SD card. Open the menu with the **Help** key and choose
`Drive A:`, `Tape:`, `Snapshot:` or the `ROMs` submenu. The
[getting started guide](doc/GETTING-STARTED.md) explains the first commands.

Documentation
-------------

Three guides come with the core. They live in `doc/` here, and are attached to
the release as well so you can keep them next to the core on the SD card:

- **[`doc/GETTING-STARTED.md`](doc/GETTING-STARTED.md)** - read this one first
  if you have never used an Amstrad CPC. It assumes you are arriving from a
  Commodore machine and says so out loud: how `CAT` is not `LOAD"$",8`, why the
  closing quote nobody types is optional, and where the `|` character lives on
  the MEGA65 keyboard (SHIFT + @) - which you need for every single disk
  command. **It is also where the download links are**: the three ROM files the
  core will not boot without, and where to find `.DSK` images and the CP/M
  disks.
- **[`doc/MANUAL-floppy.md`](doc/MANUAL-floppy.md)** - the manual for the real
  floppy drive: which disks it will accept (720K DD), how to switch it on, what
  the two menu actions do, and what the drive LED is telling you.
- **[`doc/MANUAL-roms-tape-snapshots.md`](doc/MANUAL-roms-tape-snapshots.md)** -
  expansion ROMs, `.CDT` tapes and `.SNA` snapshots (version 1.4).

Feature overview
----------------

- **Machine**: Amstrad CPC 6128 (128 KB RAM), PAL video, Locomotive-compatible
  keyboard mapping on the MEGA65 keyboard, and joystick support with swappable
  ports.
- **ROMs (not included)**: the core loads three mandatory 16 KB files from
  `/cpc4mega65/` on the SD card - `os6128.rom`, `basic6128.rom` and
  `amsdos.rom` - and does not boot without them. They are Amstrad firmware and
  are not mine to distribute. If one is missing, the core names the file it
  could not find rather than failing silently.
- **Expansion ROMs** (1.4): the OS and all 16 upper ROM banks can be loaded
  from the menu, and `rom01.rom` ... `rom15.rom` in `/cpc4mega65/` are loaded
  at power-on if present. Space on a menu line removes what was loaded; `OS`,
  BASIC and AMSDOS then go back to the 6128 ROMs.
- **Tapes and snapshots** (1.4): `.CDT` tapes play at real speed through the
  CPC's own loader (`|TAPE`, `RUN"`), and `.SNA` snapshots start instantly.
  See [`doc/MANUAL-roms-tape-snapshots.md`](doc/MANUAL-roms-tape-snapshots.md).
- **Disk drives**: two virtual drives, `Drive A:` and `Drive B:`, each able to
  mount a `.DSK` or `.EDSK` image from the SD card, exactly like any other
  MiSTer2MEGA65 core.
- **Real floppy drive**: either virtual drive can be replaced by the MEGA65's
  own internal 3.5" drive. See the next section; this is the headline feature.
- **Video**: CRT emulation, 4:3 / 5:4 / 16:9 HDMI aspect ratios, HDMI zoom.
- **Audio**: audio improvement filter.
- **Settings**: remembered across power cycles, with one deliberate exception
  (see "Actions are never remembered" below).

The real floppy drive
---------------------

Set `Internal floppy` to `Drive A:` or `Drive B:` in the Options menu and that
drive stops being an image and becomes the physical 3.5" drive in your MEGA65.
The other drive keeps working as a `.DSK` image from the SD card.

From then on the CPC uses the disk the way it would use its own drive. Every
read and every write goes through the emulated uPD765 to the real disk, one
sector at a time, and the command waits until the sector has actually been
read or written - which is also what a real uPD765 does. `CAT`, `LOAD`, `SAVE`,
`|ERA`, CP/M, and formatting from a CPC program all work on the physical disk.
Write-protected disks and an empty drive are reported to the CPC exactly as a
real drive would report them, so AMSDOS shows its own messages.

The submenu also has two actions of its own:

| Menu item | What it does |
|---|---|
| `FORMAT WHOLE DISK !!` | Formats all 40 tracks in CPC DATA format (single sided, 9 x 512-byte sectors, IDs `&C1`-`&C9`). **Destroys the disk data.** |
| `COPY IMAGE TO DISK !!` | Writes the `.DSK` mounted in the *other* drive onto the physical disk, track by track, with each track's own sector IDs. **Destroys the disk data.** |

### What the LED tells you

| LED | Meaning |
|---|---|
| **red** | the CPC is reading or writing a disk right now |
| **yellow** | the physical drive is spinning, nothing is being transferred |
| **white** | `FORMAT` or `COPY` from the menu is writing |
| **green flash** | `FORMAT` / `COPY` finished correctly |
| **amber flash** | finished with failed tracks or sectors, or there was no disk |
| **red flash** | refused: the disk is write-protected, or the file is not a `.DSK` |

Nothing is ever pending: once the LED is not red, everything the CPC wrote is
on the disk.

### Actions are never remembered

`FORMAT` and `COPY` are *actions*, not settings. They are cleared every time the
core starts on purpose: the framework's settings file stores every menu bit
alike, so without this, a core that was switched off with `FORMAT` ticked would
format whatever disk was in the drive at power-on. `Internal floppy` is
remembered because it is a state.

Actions also untick themselves as soon as the operation ends, so you never have
to remember to clear them before running the same one again.

Known issues
------------

### What `COPY IMAGE TO DISK` can reproduce

The copier writes 512-byte sectors, which is what CPC DATA, SYSTEM and nearly
every other CPC disk use. Deleted-data sectors are written as deleted. Tracks
that are empty in an EDSK are skipped.

It does **not** reproduce copy protection: sectors of other sizes are left
formatted but empty, and sectors that the image records with a data error or
without a data field are not written. A protected original copied this way
will usually not work. Version 1.0's copier went further here, and refused
images it could not reproduce exactly; it belonged to the old in-memory
design, which version 1.2 replaces. Copying protected originals properly needs
a flux-level copier and is on the roadmap.

### Other known issues

- **The CPC runs at its authentic 50.08 Hz while HDMI outputs exactly 50.000
  Hz**, so one frame is dropped every 12.5 seconds. It is on the roadmap.
- **Some small VGA monitors frame the picture badly.** The VGA output is
  576p at 50 Hz (31.25 kHz), which is not a VESA PC mode. A 10" monitor tested
  here shows it shifted and cut on one side - and does the same with other
  MEGA65 cores - while a normal PC monitor shows the same build correctly.
- **Switching the drive off in the middle of a write** loses the sector or
  track being written. Closing the write gate immediately is the correct thing
  to do; let the operation finish.
- **`Audio improvements` applies a filter that was tuned for a C64**, not for a
  CPC. The MiSTer Amstrad core defines no audio filter at all, so there were no
  correct values to copy from it and the framework's C64 defaults are still in
  place. It is a low-pass, so it does not damage the sound - but it does not
  model the 6128's output stage either. Doing it properly means deriving the
  coefficients from the real hardware, which is on the roadmap.
- **The machine is always a 6128 (128 KB).** There is no model selector
  yet, but the 464 or 664 firmware can be loaded in the `ROMs` submenu (`OS:`
  and `ROM 0 BASIC:`), and software for those models then runs on it.
  Snapshots taken on a 464 or 664 need exactly that: without their own OS and
  BASIC most of them reset the CPC (see the ROMs/tape/snapshots manual). A
  model selector is planned for 1.5.
- **Comments in the source refer to `DECISIONES.md`, which is not here.** It is
  a day-by-day development log kept outside this repository and deliberately
  not published. Where a decision matters to someone reading the code, the
  reasoning is in the comment itself, so nothing is hidden behind that name -
  but the dangling reference is real and you will run into it.

Intentional design choices
--------------------------

### The physical drive is driven sector by sector, like the real thing

Up to version 1.0 the core read the whole disk into an image in memory (26
seconds), let the CPC use that image, and wrote changed tracks back later.
Version 1.2 follows the model of the z486 core instead: the uPD765 asks the
drive for each sector, by its ID, and waits for the answer. It costs nothing in
speed - a real CPC drive also waits for each sector to come round - and it
removes the pre-read, the dirty-track map, the write-back and the "do not eject
yet" state all at once. The controller's own command logic is untouched; the
changes to `u765.sv` are listed in `doc/m2m/exceptions.md`.

### `COPY` needs a `.DSK` in the other drive

The copier's source is the image mounted in the *other* drive - if `Internal
floppy` is `Drive A:`, it copies the `.DSK` in `Drive B:`. A file that is not a
`.DSK` or EDSK is refused before the disk is touched.

Building
--------

The project targets Vivado 2022.2. There is one build script per board:

```bash
vivado -mode batch -source CORE/build_core.tcl
```

```bash
vivado -mode batch -source CORE/build_core_r3.tcl
```

The first builds for R6, the second for R3. `build_core_r3.tcl` only selects
the board and runs `build_core.tcl`, because the R3 and R6 projects are the
same sources with different top-level entities and constraints. Both scripts
find everything relative to their own location, so the repository can live in
any folder. Clone it with its submodules (`git clone --recursive`).

On Windows, the QNICE firmware is assembled through WSL: the build expects an
Ubuntu distribution with the QNICE toolchain built in
`M2M/QNICE/assembler` (see `M2M/QNICE/tools/make-toolchain.sh`).

The build script checks timing after implementation and **fails the build on
negative slack**. Vivado will happily write a bitstream that does not meet
timing, but the resulting core fails erratically on real hardware.

The QNICE Shell firmware is reassembled automatically at the start of synthesis
(`CORE/m2m-rom/synth_pre.tcl`), which also regenerates the menu index constants
from `CORE/vhdl/mega65.vhd`, so a menu change can never leave a stale index
behind in the firmware. **The build stops if that reassembly did not actually
happen** - it checks that the firmware image is newer than its sources, rather
than trusting the exit code of the script that builds it. That matters more
than it sounds: a stale firmware passes timing cleanly, because the contents of
an initialised BRAM never touch the critical path, and the only symptom is menu
lines that do somebody else's job.

Credits
-------

See `AUTHORS`. In short: the Amstrad CPC hardware is Amstrad plc's, the MiSTer
core is the MiSTer Development Team's, the framework is MiSTer2MEGA65's, and
the MEGA65 port is mine. **No Amstrad ROMs are included.**

The internal floppy drive builds on the floppy code of **z486 for MEGA65** by
TiwazM: its MFM data separator and writer are used here, and the way it drives
the drive sector by sector is the model this core follows. The data separator's
digital PLL comes from sy2002's **AExp**. **Megamiga** by johansmolinski was a
useful reference for the drive mechanics.

Particular thanks to **sy2002** for MiSTer2MEGA65 and for his help along the
way. The framework is what makes a port like this the work of weeks rather than
months - the QNICE Shell, the on-screen menu, the HDMI pipeline and the SD card
handling are all his and his team's, and none of it had to be invented here. He
also took the time to answer the questions raised upstream during this port,
both on how a menu item that performs an *action* should behave and on where
physical floppy drive work had already been done in the C64 core. That guidance
is shaping where this port goes next.
